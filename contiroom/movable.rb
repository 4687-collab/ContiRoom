# 움직이는 부품: 여닫이(hinge), 밀기(slide), 켜고 끄기(switch).
# 부품마다 속성(attribute)에 종류, 축, 범위, 지금 값(0 = 닫힘/꺼짐, 1 = 활짝 열림/켜짐)을 적어 둔다.
require 'json'

module ContiRoom
  module Movable
    DICT = 'contiroom'.freeze
    KINDS = { 'hinge' => '여닫이', 'slide' => '밀기', 'switch' => '켜고 끄기' }.freeze

    def self.container?(ent)
      ent.is_a?(Sketchup::Group) || ent.is_a?(Sketchup::ComponentInstance)
    end

    def self.movable?(ent)
      container?(ent) && KINDS.key?(ent.get_attribute(DICT, 'kind').to_s)
    end

    # 부품이 들어 있는 곳까지의 변환(모델 좌표 → 부모 좌표 계산용). 못 찾으면 nil.
    def self.parent_transform(entities, target, transform = Geom::Transformation.new)
      entities.each do |ent|
        return transform if ent == target
        next unless container?(ent)
        found = parent_transform(ent.definition.entities, target, transform * ent.transformation)
        return found if found
      end
      nil
    end

    def self.all(entities = Sketchup.active_model.entities, seen = {}, out = [])
      entities.each do |ent|
        next unless container?(ent)
        out << ent if movable?(ent)
        definition = ent.definition
        next if seen[definition]
        seen[definition] = true
        all(definition.entities, seen, out)
      end
      out
    end

    def self.label(ent)
      text = ent.get_attribute(DICT, 'label').to_s
      text = ent.name.to_s if text.empty?
      text.empty? ? "부품 #{ent.entityID}" : text
    end

    def self.value(ent)
      ent.get_attribute(DICT, 'value', 0.0).to_f
    end

    def self.describe(ent)
      { id: ent.entityID, name: label(ent), kind: ent.get_attribute(DICT, 'kind'), value: value(ent).round(2) }
    end

    # opts: 'kind', 'name', 'pivot_mm', 'axis' (모델 좌표), 'max' (hinge: 도, slide: mm),
    #       'on_color', 'off_color' ([r, g, b])
    def self.register(ent, opts)
      model = Sketchup.active_model
      kind = opts['kind'].to_s
      raise "kind 는 #{KINDS.keys.join(', ')} 중 하나여야 합니다." unless KINDS.key?(kind)
      raise '그룹이나 컴포넌트만 움직이는 부품으로 등록할 수 있습니다.' unless container?(ent)
      parent = parent_transform(model.entities, ent)
      raise '모델 안에서 이 물체를 찾지 못했습니다.' unless parent
      model.start_operation('움직이는 부품 등록', true)
      ent.set_attribute(DICT, 'kind', kind)
      ent.set_attribute(DICT, 'label', opts['name'].to_s.strip)
      ent.set_attribute(DICT, 'value', 0.0)
      if kind == 'switch'
        on = opts['on_color'].is_a?(Array) ? opts['on_color'].first(3).map(&:to_i) : [255, 236, 170]
        off = opts['off_color'].is_a?(Array) ? opts['off_color'].first(3).map(&:to_i) : [150, 150, 150]
        ent.set_attribute(DICT, 'on_color', on)
        ent.set_attribute(DICT, 'off_color', off)
        paint(ent, 0.0)
      else
        axis_in = opts['axis'].is_a?(Array) && opts['axis'].length == 3 ? opts['axis'].map(&:to_f) : nil
        raise 'axis [x, y, z] 가 필요합니다.' unless axis_in && axis_in.any? { |v| v.abs > 1e-6 }
        to_local = parent.inverse
        axis = Geom::Vector3d.new(*axis_in).transform(to_local)
        axis.normalize!
        ent.set_attribute(DICT, 'axis', axis.to_a)
        # 이동하거나 회전시킨 부품의 축은 부품 자체 좌표에서 다시 계산한다.
        local_axis = axis.transform(ent.transformation.inverse)
        ent.set_attribute(DICT, 'local_axis', local_axis.to_a)
        if kind == 'hinge'
          pivot_in = opts['pivot_mm']
          raise 'hinge 는 pivot_mm [x, y, z] (경첩 위의 한 점)가 필요합니다.' unless pivot_in.is_a?(Array) && pivot_in.length == 3
          pivot = Geom::Point3d.new(*pivot_in.map { |v| v.to_f.mm }).transform(to_local)
          ent.set_attribute(DICT, 'pivot', pivot.to_a.map(&:to_f))
          local_pivot = pivot.transform(ent.transformation.inverse)
          ent.set_attribute(DICT, 'local_pivot', local_pivot.to_a.map(&:to_f))
          max = opts['max'].to_f
          ent.set_attribute(DICT, 'max', max.abs < 1e-6 ? 90.0 : max)
        else
          max = opts['max'].to_f
          raise 'slide 는 max (끝까지 밀었을 때 이동 거리 mm)가 필요합니다.' if max.abs < 1e-6
          # 모델 좌표계의 이동 길이를 부모 좌표계 길이로 바꾼다.
          factor = axis.transform(parent).length.to_f
          raise '축 방향의 배율을 구할 수 없습니다.' if factor < 1e-9
          ent.set_attribute(DICT, 'max', max.mm.to_f / factor)
        end
      end
      model.commit_operation
      describe(ent)
    rescue StandardError
      model.abort_operation
      raise
    end

    def self.paint(ent, value)
      model = Sketchup.active_model
      on = value >= 0.5
      rgb = ent.get_attribute(DICT, on ? 'on_color' : 'off_color')
      name = "콘티룸 #{on ? '켜짐' : '꺼짐'} #{rgb.join('-')}"
      material = model.materials[name] || model.materials.add(name)
      material.color = Sketchup::Color.new(*rgb)
      ent.material = material
    end

    # 작업(operation) 밖에서 부른다. 값은 0~1.
    def self.apply(ent, target)
      target = [[target.to_f, 0.0].max, 1.0].min
      kind = ent.get_attribute(DICT, 'kind')
      if kind == 'switch'
        target = target >= 0.5 ? 1.0 : 0.0
        paint(ent, target)
      else
        delta = (target - value(ent)) * ent.get_attribute(DICT, 'max').to_f
        if delta.abs > 1e-9
          local_axis = ent.get_attribute(DICT, 'local_axis')
          axis = if local_axis
                   Geom::Vector3d.new(*local_axis).transform(ent.transformation).normalize
                 else
                   Geom::Vector3d.new(*ent.get_attribute(DICT, 'axis'))
                 end
          if kind == 'hinge'
            local_pivot = ent.get_attribute(DICT, 'local_pivot')
            pivot = if local_pivot
                      Geom::Point3d.new(*local_pivot).transform(ent.transformation)
                    else
                      Geom::Point3d.new(*ent.get_attribute(DICT, 'pivot'))
                    end
            ent.transform!(Geom::Transformation.rotation(pivot, axis, delta.degrees))
          else
            axis.length = delta.abs
            axis.reverse! if delta < 0
            ent.transform!(Geom::Transformation.translation(axis))
          end
        end
      end
      ent.set_attribute(DICT, 'value', target)
      target
    end

    def self.set(ents, target, op_name = '부품 움직이기')
      model = Sketchup.active_model
      model.start_operation(op_name, true)
      ents.each { |ent| apply(ent, target) }
      model.commit_operation
      ents.map { |ent| describe(ent) }
    rescue StandardError
      model.abort_operation
      raise
    end

    # target: entity id(숫자), 'all', 종류(hinge/slide/switch), 또는 이름의 일부
    def self.find(target)
      parts = all
      text = target.to_s.strip
      return [] if text.empty?
      return parts if text == 'all'
      return parts.select { |e| e.get_attribute(DICT, 'kind') == text } if KINDS.key?(text)
      return parts.select { |e| e.entityID == text.to_i } if text =~ /\A\d+\z/
      parts.select { |e| label(e).include?(text) }
    end

    # ---------- 컷마다 부품 상태 기억 ----------

    def self.snapshot
      states = {}
      all.each { |ent| states[ent.persistent_id.to_s] = value(ent) }
      states
    end

    def self.remember(page)
      page.set_attribute(DICT, 'states', JSON.generate(snapshot))
    end

    def self.restore(states)
      model = Sketchup.active_model
      states.each do |pid, val|
        ent = model.find_entity_by_persistent_id(pid.to_i)
        apply(ent, val) if ent && movable?(ent)
      end
    end

    # 그 컷에 기억된 상태. 없으면 nil.
    def self.states_of(page)
      data = JSON.parse(page.get_attribute(DICT, 'states').to_s)
      data.is_a?(Hash) ? data : nil
    rescue StandardError
      nil
    end

    # ---------- 클릭해서 열고 닫는 도구 ----------

    class ToggleTool
      def activate
        Sketchup.status_text = '콘티룸: 문, 서랍, 조명을 클릭하면 열고 닫거나 켜고 끕니다. 다른 도구를 고르면 끝납니다.'
      end

      def onLButtonDown(_flags, x, y, view)
        helper = view.pick_helper
        helper.do_pick(x, y)
        path = helper.path_at(0) || []
        part = path.reverse.find { |ent| Movable.movable?(ent) }
        unless part
          Sketchup.status_text = '콘티룸: 여기에는 움직이는 부품이 없습니다.'
          return
        end
        target = Movable.value(part) > 0.01 ? 0.0 : 1.0
        Movable.set([part], target, target > 0 ? '열기 / 켜기' : '닫기 / 끄기')
        Sketchup.status_text = "콘티룸: #{Movable.label(part)} #{target > 0 ? '열림 / 켜짐' : '닫힘 / 꺼짐'}"
        view.invalidate
      rescue StandardError => e
        Sketchup.status_text = "콘티룸: #{e.message}"
      end
    end
  end
end
