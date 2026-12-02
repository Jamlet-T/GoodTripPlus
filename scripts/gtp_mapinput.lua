-- 以实际报给引擎的 ACTION_MAP 为准。原生在游戏更新期间读键，绘图只消费已提交状态。
return function(gt, api)
  if not api or type(api.GetConfig)~='function' or type(api.IsLarge)~='function'
    or type(api.GetTransparency)~='function' then return end
  -- 开局／首次绘图仍检查原生回调是否已注册，但不会再包一层绘图方法。
  if gt.replace_minimap_map_input then
    api._gtpNativeMapInputWrapped=gt:replace_minimap_map_input(api)
  end
  if api._gtpMapInputInstalled then return end
  api._gtpMapInputInstalled=true

  local original_transparency=api.GetTransparency
  local pending_frame,pending_clock,pending_controller,pending_down
  local frame,controller,held_frames,ready,recovering=nil,nil,0,false,false
  local hold_id,hold_sequence=nil,0

  function gt:sample_engine_map_input(tick,clock,owner)
    if pending_frame~=tick or pending_clock~=clock or pending_controller~=owner then
      pending_frame,pending_clock,pending_controller=tick,clock,owner
      pending_down=gt:is_map_key_pressed(owner)
    end
    return pending_down
  end

  function gt:reset_map_input(interrupted)
    pending_frame,pending_clock,pending_controller,pending_down=nil,nil,nil,nil
    frame,controller,held_frames,ready,recovering=nil,nil,0,false,interrupted==true
    hold_id=nil
  end

  function gt:advance_map_input(tick,clock,owner,j514)
    if owner==nil then gt:reset_map_input(true); return end
    if tick==frame and owner==controller then return end
    if frame~=nil and (tick~=frame+1 or owner~=controller) then
      held_frames,recovering,hold_id=0,true,nil
    end
    -- J514 的原生查询发生在 Game:GetFrameCount() 递增前，查询和 POST_UPDATE 在同一全局帧。
    -- 旧 API 允许同一个游戏帧内提交，但同样不可消费其它全局帧或其它设备的样本。
    local matched=pending_controller==owner and pending_clock==clock
      and (pending_frame==tick-1 or (not j514 and pending_frame==tick))
    local down=pending_down
    pending_frame,pending_clock,pending_controller,pending_down=nil,nil,nil,nil
    frame,controller=tick,owner
    if not matched then
      -- 没看到有效输入不是松键；不翻转模式，也不让旧光标提交传送。
      held_frames,ready,recovering,hold_id=0,false,true,nil
    elseif down then
      if held_frames==0 then
        hold_sequence=hold_sequence+1
        hold_id=hold_sequence
      end
      held_frames,ready=held_frames+1,true
    else
      if recovering then
        hold_id=nil
      elseif held_frames>0 and type(api.NextMapDisplayMode)=='function'
        and (held_frames<=8 or (api:GetConfig('DisplayMode')==3 and held_frames==9)) then
        api:NextMapDisplayMode()
      end
      held_frames,ready,recovering=0,not recovering,false
    end
  end

  function gt:read_map_hold(tick,owner)
    if tick~=frame or owner~=controller then return false,false,0 end
    -- 正常松手后保留本次按住的编号，供光标确认目标仍属于这次按键。
    return held_frames>0,ready,held_frames,hold_id
  end

  -- 隐藏房标记和地图边界共用原有的 3 帧等待与 9 帧淡入。
  function gt:get_map_hold_fade()
    local _,_,frames=gt:get_map_hold_state()
    return math.min(math.max(frames-3,0),9)/9
  end

  function api:IsLarge(...)
    local held=gt:get_map_hold_state()
    return held or self:GetConfig('DisplayMode')==3
  end
  function api:GetTransparency(...)
    local value=original_transparency(self,...)
    local held,_,frames=gt:get_map_hold_state()
    if not held or not self:GetConfig('LargeMapFadeInOnHold') then return value end
    local base=gt:get_map_base_opacity(self)
    return base+(1-base)*math.min(frames/5,1)
  end
end
