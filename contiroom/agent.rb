# Claude Code 또는 Codex CLI 를 헤드리스로 띄우고, 출력 파일을 타이머로 읽어 온다.
# (SketchUp 의 Ruby 스레드와 파이프는 믿을 수 없어서 파일 리다이렉트 + 폴링을 쓴다.)
require 'json'
require 'fileutils'

module ContiRoom
  class Agent
    WINDOWS = (RUBY_PLATFORM =~ /mswin|mingw/) ? true : false
    ALLOWED_TOOLS = 'mcp__sketchup,Read'.freeze
    BACKENDS = %w[claude codex].freeze
    TOKEN_ENV = 'CONTIROOM_TOKEN'.freeze

    attr_reader :workdir

    def initialize(workdir)
      @workdir = workdir
      FileUtils.mkdir_p(@workdir)
      # CLI의 세션 검색은 기존 작업 폴더를 사용하되 창별 입출력 파일은 분리한다.
      @io_dir = File.join(@workdir, "instance_#{Process.pid}")
      FileUtils.mkdir_p(@io_dir)
      @pid = nil
    end

    def running?
      !@pid.nil?
    end

    def self.extra_dirs
      home = ENV['HOME'] || ENV['USERPROFILE'] || ''
      dirs = [File.join(home, '.local', 'bin'), File.join(home, '.claude', 'local')]
      if WINDOWS
        dirs << File.join(ENV['APPDATA'].to_s, 'npm')
      else
        dirs.concat(['/opt/homebrew/bin', '/usr/local/bin', File.join(home, '.npm-global', 'bin')])
        # nvm, volta 등으로 깐 Node 는 Finder 에서 켠 스케치업의 PATH 에 없다.
        dirs.concat(Dir.glob(File.join(home, '.nvm', 'versions', 'node', '*', 'bin')).sort.reverse)
        dirs << File.join(home, '.volta', 'bin')
      end
      dirs.select { |d| File.directory?(d) }
    end

    def self.search_path
      (ENV['PATH'].to_s.split(File::PATH_SEPARATOR) + extra_dirs).uniq
    end

    def self.find_cli(backend, override = nil)
      return override if override && !override.empty? && File.file?(override)
      names = WINDOWS ? %w[.exe .cmd .bat].map { |e| backend + e } : [backend]
      search_path.each do |dir|
        names.each do |n|
          path = File.join(dir, n)
          return path if File.file?(path)
        end
      end
      nil
    end

    # opts: :backend, :cli, :mcp_url, :token, :model, :session_id, :images
    def start(prompt, opts)
      raise 'AI 가 이미 작업 중입니다.' if running?
      @in = File.join(@io_dir, 'prompt.txt')
      @out = File.join(@io_dir, 'out.jsonl')
      @err = File.join(@io_dir, 'err.txt')
      File.open(@in, 'wb') { |f| f.write(prompt) }
      File.open(@out, 'wb') { |f| f.write('') }
      File.open(@err, 'wb') { |f| f.write('') }
      @backend = opts[:backend]
      model = opts[:model].to_s =~ /\A[\w.\-\[\]]+\z/ ? opts[:model] : nil
      session = opts[:session_id].to_s =~ /\A[\w\-]+\z/ ? opts[:session_id] : nil
      # CLI 가 있는 폴더를 맨 앞에 둔다(같은 폴더의 node 를 찾을 수 있게).
      path = ([File.dirname(opts[:cli].to_s)] + self.class.search_path).uniq
      env = { 'PATH' => path.join(File::PATH_SEPARATOR), TOKEN_ENV => opts[:token] }
      args = @backend == 'codex' ? codex_args(opts, model, session) : claude_args(opts, model, session)
      @offset = 0
      @partial = ''.b
      @pid = WINDOWS ? spawn_windows(env, opts[:cli], args) : spawn_unix(env, opts[:cli], args)
    end

    # 새로 들어온 이벤트(Hash) 배열. 프로세스가 끝나면 마지막에 {'type'=>'_exit', ...} 가 붙는다.
    def poll
      return [] unless running?
      done = begin
        !Process.waitpid(@pid, Process::WNOHANG).nil?
      rescue Errno::ECHILD
        true
      end
      events = read_events(done)
      if done
        @pid = nil
        stderr = begin
          File.binread(@err).force_encoding('UTF-8').scrub.strip
        rescue StandardError
          ''
        end
        events << { 'type' => '_exit', 'stderr' => stderr[-1500, 1500] || stderr }
      end
      events
    end

    def stop
      return unless running?
      if WINDOWS
        system("taskkill /PID #{@pid} /T /F >NUL 2>&1")
      else
        begin
          Process.kill('TERM', -@pid)
        rescue StandardError
          begin
            Process.kill('TERM', @pid)
          rescue StandardError
            nil
          end
        end
      end
    end

    private

    def claude_args(opts, model, session)
      cfg = File.join(@io_dir, 'mcp.json')
      File.open(cfg, 'wb') do |f|
        f.write(JSON.generate(mcpServers: { sketchup: {
          type: 'http', url: opts[:mcp_url],
          headers: { 'Authorization' => "Bearer #{opts[:token]}" }
        } }))
      end
      args = ['-p', '--output-format', 'stream-json', '--verbose', '--strict-mcp-config',
              '--mcp-config', cfg, '--allowedTools', ALLOWED_TOOLS]
      args.concat(['--model', model]) if model
      args.concat(['--resume', session]) if session
      args
    end

    # 프롬프트는 stdin 으로 들어간다. 설정 값은 따옴표 없이 넘겨도 문자열로 읽힌다.
    def codex_args(opts, model, session)
      args = ['exec']
      args.concat(['resume', session]) if session
      args.concat(['--json', '--skip-git-repo-check',
                   '-c', 'sandbox_mode=read-only',
                   '-c', 'approval_policy=never',
                   '-c', "mcp_servers.sketchup.url=#{opts[:mcp_url]}",
                   '-c', "mcp_servers.sketchup.bearer_token_env_var=#{TOKEN_ENV}",
                   '-c', 'mcp_servers.sketchup.default_tools_approval_mode=approve'])
      args.concat(['-m', model]) if model
      (opts[:images] || []).each { |img| args.concat(['-i', img]) }
      args
    end

    # 두 CLI 의 출력 형식을 하나로 맞춘다: session / text / tool / error / result
    def normalize(ev)
      @backend == 'codex' ? normalize_codex(ev) : normalize_claude(ev)
    end

    def normalize_claude(ev)
      case ev['type']
      when 'system'
        ev['subtype'] == 'init' && ev['session_id'] ? [{ 'type' => 'session', 'id' => ev['session_id'] }] : []
      when 'assistant'
        blocks = (ev['message'] || {})['content']
        return [] unless blocks.is_a?(Array)
        blocks.map do |b|
          if b['type'] == 'text'
            { 'type' => 'text', 'text' => b['text'].to_s }
          elsif b['type'] == 'tool_use'
            { 'type' => 'tool', 'name' => b['name'].to_s.sub(/\Amcp__sketchup__/, ''), 'input' => b['input'] || {} }
          end
        end.compact
      when 'result'
        out = []
        out << { 'type' => 'session', 'id' => ev['session_id'] } if ev['session_id']
        out << { 'type' => 'error', 'text' => ev['result'].to_s } if ev['is_error']
        out << { 'type' => 'result' }
      else []
      end
    end

    def normalize_codex(ev)
      item = ev['item'] || {}
      case ev['type']
      when 'thread.started'
        ev['thread_id'] ? [{ 'type' => 'session', 'id' => ev['thread_id'] }] : []
      when 'item.started'
        return [] unless item['type'] == 'mcp_tool_call'
        input = item['arguments']
        input = (JSON.parse(input) rescue {}) if input.is_a?(String)
        [{ 'type' => 'tool', 'name' => item['tool'].to_s, 'input' => input.is_a?(Hash) ? input : {} }]
      when 'item.completed'
        if item['type'] == 'agent_message'
          [{ 'type' => 'text', 'text' => item['text'].to_s }]
        elsif item['type'] == 'error'
          [{ 'type' => 'error', 'text' => item['message'].to_s }]
        else []
        end
      when 'turn.completed' then [{ 'type' => 'result' }]
      when 'turn.failed'
        [{ 'type' => 'error', 'text' => (ev['error'] || {})['message'].to_s }, { 'type' => 'result' }]
      when 'error' then [{ 'type' => 'error', 'text' => ev['message'].to_s }]
      else []
      end
    end

    def spawn_unix(env, cli, args)
      Process.spawn(env, cli, *args, in: @in, out: @out, err: @err, chdir: @workdir, pgroup: true)
    end

    def q(str)
      '"' + str.to_s.tr('"', '') + '"'
    end

    # 콘솔 창이 뜨지 않도록 wscript 로 숨겨서 실행한다.
    def spawn_windows(env, cli, args)
      inner = ([q(cli)] + args.map { |a| q(a) }).join(' ')
      inner << " < #{q(@in)} > #{q(@out)} 2> #{q(@err)}"
      command = "cmd /c \"#{inner}\""
      vbs = File.join(@io_dir, 'run.vbs')
      script = "Set sh = CreateObject(\"WScript.Shell\")\r\n" \
               "sh.CurrentDirectory = \"#{@workdir.tr('/', '\\')}\"\r\n" \
               "sh.Run \"#{command.gsub('"', '""')}\", 0, True\r\n"
      File.open(vbs, 'wb') { |f| f.write("\uFEFF#{script}".encode('UTF-16LE')) }
      Process.spawn(env, 'wscript.exe', '//B', '//Nologo', vbs)
    end

    def read_events(done = false)
      chunk = File.open(@out, 'rb') do |f|
        f.seek(@offset)
        f.read
      end
      if chunk && !chunk.empty?
        @offset += chunk.bytesize
        @partial << chunk
      elsif !done
        return []
      end
      @partial << "\n" if done && !@partial.empty? && !@partial.end_with?("\n")
      lines = @partial.split("\n", -1)
      @partial = lines.pop || ''.b
      lines.map do |line|
        begin
          obj = JSON.parse(line.force_encoding('UTF-8').scrub('?'))
          obj.is_a?(Hash) ? normalize(obj) : []
        rescue JSON::ParserError
          []
        end
      end.flatten
    rescue SystemCallError
      []
    end
  end
end
