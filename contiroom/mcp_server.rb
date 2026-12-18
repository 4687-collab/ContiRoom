# SketchUp 안에서 도는 최소한의 MCP(Streamable HTTP) 서버.
# 스레드를 쓰지 않고, UI 타이머가 poll 을 불러 줄 때만 소켓을 처리한다.
require 'socket'
require 'json'
require 'securerandom'

module ContiRoom
  class McpServer
    MAX_REQUEST = 16 * 1024 * 1024
    CLIENT_TIMEOUT = 30

    attr_reader :port, :token

    # handler: instructions / tool_list / call_tool(name, args) => [content, is_error]
    def initialize(handler)
      @handler = handler
      @token = SecureRandom.hex(24)
      @server = TCPServer.new('127.0.0.1', 0)
      @port = @server.addr[1]
      @clients = []
    end

    def url
      "http://127.0.0.1:#{@port}/mcp"
    end

    def close
      @clients.each { |c| close_sock(c[:sock]) }
      @clients = []
      close_sock(@server)
      @server = nil
    end

    def poll
      return unless @server
      accept_new
      @clients.dup.each { |c| service(c) }
    end

    private

    def close_sock(sock)
      sock.close if sock && !sock.closed?
    rescue StandardError
      nil
    end

    def accept_new
      loop do
        sock = @server.accept_nonblock
        @clients << { sock: sock, buf: ''.b, at: Time.now }
      end
    rescue IO::WaitReadable, Errno::EINTR, Errno::ECONNABORTED
      nil
    end

    def drop(client)
      close_sock(client[:sock])
      @clients.delete(client)
    end

    def service(client)
      begin
        loop { client[:buf] << client[:sock].read_nonblock(65_536) }
      rescue IO::WaitReadable, Errno::EINTR
        nil
      rescue EOFError, SystemCallError, IOError
        return drop(client)
      end
      return drop(client) if client[:buf].bytesize > MAX_REQUEST
      head_end = client[:buf].index("\r\n\r\n")
      if head_end.nil?
        drop(client) if Time.now - client[:at] > CLIENT_TIMEOUT
        return
      end
      head = client[:buf][0, head_end]
      lines = head.split("\r\n")
      verb, _path = lines.shift.to_s.split(' ')
      headers = {}
      lines.each do |l|
        k, v = l.split(':', 2)
        headers[k.strip.downcase] = v.to_s.strip if k
      end
      length = headers['content-length'].to_i
      body = client[:buf][(head_end + 4)..-1] || ''
      if body.bytesize < length
        drop(client) if Time.now - client[:at] > CLIENT_TIMEOUT
        return
      end
      status, payload = handle_http(verb, headers, body[0, length])
      respond(client[:sock], status, payload)
      drop(client)
    end

    def handle_http(verb, headers, body)
      return [405, nil] unless verb == 'POST'
      return [401, nil] unless headers['authorization'] == "Bearer #{@token}"
      begin
        msg = JSON.parse(body.force_encoding('UTF-8'))
      rescue JSON::ParserError
        return [400, { jsonrpc: '2.0', id: nil, error: { code: -32_700, message: 'Parse error' } }]
      end
      if msg.is_a?(Array)
        out = msg.map { |m| dispatch(m) }.compact
        return out.empty? ? [202, nil] : [200, out]
      end
      res = dispatch(msg)
      res ? [200, res] : [202, nil]
    end

    def dispatch(msg)
      return nil unless msg.is_a?(Hash) && msg['method'] && msg.key?('id')
      id = msg['id']
      params = msg['params'] || {}
      result =
        case msg['method']
        when 'initialize'
          {
            protocolVersion: params['protocolVersion'] || '2025-03-26',
            capabilities: { tools: {} },
            serverInfo: { name: 'sketchup', version: ContiRoom::VERSION },
            instructions: @handler.instructions
          }
        when 'ping'
          {}
        when 'tools/list'
          { tools: @handler.tool_list }
        when 'tools/call'
          content, is_error = @handler.call_tool(params['name'].to_s, params['arguments'] || {})
          { content: content, isError: is_error ? true : false }
        else
          return { jsonrpc: '2.0', id: id, error: { code: -32_601, message: 'Method not found' } }
        end
      { jsonrpc: '2.0', id: id, result: result }
    rescue Exception => e # rubocop:disable Lint/RescueException
      { jsonrpc: '2.0', id: id, error: { code: -32_603, message: "#{e.class}: #{e.message}" } }
    end

    REASONS = { 200 => 'OK', 202 => 'Accepted', 400 => 'Bad Request', 401 => 'Unauthorized',
                405 => 'Method Not Allowed' }.freeze

    def respond(sock, status, payload)
      body = payload ? JSON.generate(ContiRoom.clean(payload)).b : ''.b
      head = "HTTP/1.1 #{status} #{REASONS[status]}\r\n"
      head << "Content-Type: application/json\r\n" if payload
      head << "Allow: POST\r\n" if status == 405
      head << "Content-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n"
      sock.write(head.b + body)
    rescue SystemCallError, IOError
      nil
    end
  end
end
