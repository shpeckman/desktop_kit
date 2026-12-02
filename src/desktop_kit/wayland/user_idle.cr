# src/desktop_kit/wayland/user_idle.cr
module DesktopKit
  # Whether the user left the keyboard and pointer alone (`App#user_idle`).
  #
  # ```
  # app.user_idle.timeout = 5.minutes
  # app.user_idle.idle? # => false
  # ```
  class UserIdle
    # Returns how long the user may leave the keyboard and pointer alone
    # before `App#on_user_idle` reports them idle, or `nil` when nothing is
    # reported.
    getter timeout : Time::Span? = nil

    # Returns whether the user is idle; see `#timeout`.
    getter? idle = false

    @notification : Wayland::Proxy? = nil

    # :nodoc:
    def initialize(@app : App, @changed : Bool ->)
    end

    # Sets how long the user may leave the keyboard and pointer alone
    # before `App#on_user_idle` reports them idle; `nil` stops the reports.
    # Callable from any thread.
    #
    # The desktop decides when the user is idle and may not tell at all;
    # while an application keeps the desktop awake (see
    # `Window#idle_inhibited=`) the user never turns idle.
    def timeout=(timeout : Time::Span?) : Time::Span?
      @timeout = timeout
      UIThread.dispatch { start } if @app.running?
      timeout
    end

    # Asks the desktop to tell when the user turns idle after `#timeout`.
    protected def start : Nil
      stop
      timeout = @timeout || return
      display = C.gdk_display_get_default
      return if display.null?
      notifier = Wayland.globals(display).try(&.idle_notifier) || return
      seat = C.gdk_display_get_default_seat(display)
      return if seat.null? || C.g_type_check_instance_is_a(seat, C.gdk_wayland_seat_get_type) == 0
      # ext_idle_notifier_v1 v1 `get_idle_notification` honours idle
      # inhibitors (v2's `get_input_idle_notification` ignores them).
      milliseconds = timeout.total_milliseconds.clamp(0, UInt32::MAX).to_u32
      notification = notifier.create(Wayland::IDLE_NOTIFIER_GET, :idle_notification, Wayland::NEW_ID, milliseconds,
        C.gdk_wayland_seat_get_wl_seat(seat))
      notification.listen do |opcode, _args|
        case opcode
        when Wayland::IDLE_IDLED   then idle_changed(true)
        when Wayland::IDLE_RESUMED then idle_changed(false)
        end
      end
      @notification = notification
    end

    # Stops the reports; the user counts as back.
    protected def stop : Nil
      @notification.try(&.destroy(Wayland::IDLE_NOTIFICATION_DESTROY))
      @notification = nil
      idle_changed(false)
    end

    private def idle_changed(idle : Bool) : Nil
      return if idle == @idle
      @idle = idle
      @changed.call(idle)
    end
  end

  abstract class App
    # Whether the user is idle, and after how long they count as idle.
    getter user_idle : UserIdle { UserIdle.new(self, ->(idle : Bool) { on_user_idle(idle) }) }

    # :showdoc:
    #
    # Called when the user turns *idle* once `UserIdle#timeout` passed
    # without input, and when they come back.
    protected def on_user_idle(idle : Bool) : Nil
    end
  end
end
