# src/desktop_kit/window/window_keys.cr
module DesktopKit
  class Window
    # The most key tables active at once.
    private KEY_TABLE_LIMIT = 8

    @sequence = [] of Trigger
    # Ends the pending sequence after `Keymap#sequence_timeout`; 0 when none
    # runs.
    @sequence_timer = 0_u32
    @sequence_keys = Pointer(Void).null
    # Key table stack lives per window, not per surface.
    @key_tables = [] of {String, Bool}

    # Keys labelling the surfaces `#pick_surface` offers, in order.
    private PICK_LABELS = "asdfghjklqwertyuiopzxcvbnm"

    # The surfaces `#pick_surface` labelled by their key, and its block;
    # nil while no pick waits.
    @pick : {Hash(Char, Surface), Proc(Surface, Nil)}? = nil

    # Labels the surfaces of the active tab, except *except*, with a key
    # each and calls the block with the surface whose key is typed next;
    # any other key cancels without calling it. Returns false when no
    # surface is left to label. A newer pick replaces a waiting one.
    def pick_surface(*, except : Surface? = nil, &block : Surface ->) : Bool
      cancel_pick
      tab = active_tab || return false
      labels = {} of Char => Surface
      tab.shown_surfaces.each do |surface|
        next if surface.same?(except)
        break if labels.size == PICK_LABELS.size
        key = PICK_LABELS[labels.size]
        labels[key] = surface
        surface.pick_label = key.to_s
      end
      return false if labels.empty?
      @pick = {labels, block}
      true
    end

    # Returns whether `#pick_surface` waits for a key.
    def picking? : Bool
      !@pick.nil?
    end

    # Ends a waiting `#pick_surface` without calling its block.
    def cancel_pick : Nil
      pick = @pick || return
      @pick = nil
      pick[0].each_value { |surface| surface.pick_label = nil }
    end

    # Takes the key a waiting pick asked for: a label calls the pick's
    # block, any other key but a modifier cancels.
    private def pick_key(keyval : UInt32) : Bool
      pick = @pick || return false
      event = C.gtk_event_controller_get_current_event(@sequence_keys)
      return false if !event.null? && C.gdk_key_event_is_modifier(event) != 0
      code = C.gdk_keyval_to_unicode(keyval)
      surface = code == 0 ? nil : pick[0][code.unsafe_chr.downcase]?
      cancel_pick
      if surface && !surface.closed?
        pick[1].call(surface)
      end
      true
    end

    # Returns the names of the active key tables, the innermost last.
    def key_tables : Array(String)
      @key_tables.map(&.[0])
    end

    # Pushes the key table *name*, popped after its first binding when
    # *once*. False for an unknown table, the innermost one, or a full
    # stack.
    protected def activate_key_table(name : String, once : Bool) : Bool
      return false unless @app.keymap.table?(name)
      return false if @key_tables.last?.try(&.[0]) == name
      if @key_tables.size >= KEY_TABLE_LIMIT
        Log.warn { "key table #{name}: #{KEY_TABLE_LIMIT} tables are active already" }
        return false
      end
      @key_tables << {name, once}
      sync_key_state
      true
    end

    protected def deactivate_key_table : Bool
      return false unless @key_tables.pop?
      sync_key_state
      true
    end

    protected def deactivate_all_key_tables : Bool
      return false if @key_tables.empty?
      @key_tables.clear
      sync_key_state
      true
    end

    # Follows the key sequences: a key that starts or continues one is
    # taken, one that completes it performs its action, and any other key
    # while one is pending ends it and is dropped.
    private def sequence_key(keyval : UInt32, state : UInt32) : Bool
      return pick_key(keyval) if @pick
      # Fast path: nothing pending, no table, no sequences.
      return false if @sequence.empty? && @key_tables.empty? && !@app.keymap.sequences?
      event = C.gtk_event_controller_get_current_event(@sequence_keys)
      return false if !event.null? && C.gdk_key_event_is_modifier(event) != 0
      mods = Mods.from_gdk(C::GdkModifierType.new(state))
      consumed = event.null? ? Mods::None : Mods.from_gdk(C.gdk_key_event_get_consumed_modifiers(event))
      # Held mods first, then without consumed ones: `shift+>` arrives as
      # `>` + Shift.
      {mods, mods & ~consumed}.each do |held|
        trigger = Trigger.new?(keyval, held) || next
        keys = @sequence + [trigger]
        case match = @app.keymap.match(@key_tables, keys)
        when Tuple
          action, table = match
          end_sequence
          # A `once` table pops only when it matched while innermost.
          @key_tables.pop if table && @key_tables.last? == {table, true}
          sync_key_state
          Log.warn { "binding #{keys.join('>')}: action #{action.detailed_name} not handled" } unless @app.perform_in(self, action)
          return true
        when true
          @sequence = keys
          restart_sequence_timer
          sync_key_state
          return true
        end
      end
      return false if @sequence.empty?
      end_sequence
      sync_key_state
      true
    end

    # Drops the pending sequence after `Keymap#sequence_timeout`, counted from
    # its latest key.
    private def restart_sequence_timer : Nil
      stop_sequence_timer
      timeout = @app.keymap.sequence_timeout || return
      @sequence_timer = Idle.after(timeout) do
        @sequence_timer = 0_u32
        @sequence.clear
        sync_key_state
      end
    end

    private def end_sequence : Nil
      stop_sequence_timer
      @sequence.clear
    end

    private def stop_sequence_timer : Nil
      Idle.cancel(@sequence_timer) unless @sequence_timer == 0
      @sequence_timer = 0_u32
    end

    # Shows the active key tables and the pending sequence in the corner
    # overlay, or hides it when there are none.
    private def sync_key_state : Nil
      parts = key_tables
      parts << @sequence.join(' ', &.label) unless @sequence.empty?
      C.gtk_label_set_label(@key_state, parts.join(" › "))
      @key_state.visible = !parts.empty?
    end
  end
end
