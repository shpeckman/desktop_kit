# src/desktop_kit/window/window_style.cr
module DesktopKit
  # Look of the application's windows and the surfaces in them.
  #
  # ```
  # app.window_style = DesktopKit::WindowStyle.new(
  #   cards: true, opacity: 0.85, unfocused_opacity: 0.7, gap: 6)
  # ```
  struct WindowStyle
    # Whether surfaces show as rounded cards with gaps between them.
    getter? cards : Bool

    # Returns the opacity of the window background, from 0 to 1.
    getter opacity : Float64

    # Returns the opacity of the surfaces of a split other than the tab's
    # active one, from 0 to 1.
    getter unfocused_opacity : Float64

    # Returns the space around each card, in pixels.
    getter gap : Int32

    # Returns the corner radius of the cards, in pixels.
    getter radius : Int32

    # Creates a style; the defaults give GTK's plain look. *gap* and
    # *radius* shape the cards of *cards*; colors stay the system theme's.
    #
    # Raises `ArgumentError` when an opacity lies outside 0..1 or when *gap*
    # or *radius* is negative.
    def initialize(*, @cards : Bool = false, @opacity : Float64 = 1.0, @unfocused_opacity : Float64 = 1.0,
                   @gap : Int32 = 4, @radius : Int32 = 12)
      {opacity: @opacity, unfocused_opacity: @unfocused_opacity}.each do |name, value|
        raise ArgumentError.new("#{name} #{value} outside 0..1") unless 0.0 <= value <= 1.0
      end
      {gap: @gap, radius: @radius}.each do |name, value|
        raise ArgumentError.new("#{name} #{value} is negative") if value < 0
      end
    end

    # :nodoc:
    # The style sheet of the options, for windows with the `desktop-kit-window`
    # class; empty for the defaults. Leaves out what `#override_css` holds.
    def to_css : String
      String.build do |css|
        if @cards
          css << "window.desktop-kit-window .surface { margin: #{@gap}px; border-radius: #{@radius}px; " \
                 "background-color: alpha(@view_bg_color, #{@opacity}); " \
                 "box-shadow: 0 0 0 1px alpha(@borders, 0.6); }\n"
          css << "window.desktop-kit-window tabview { margin: #{@gap}px; }\n"
        end
        if @unfocused_opacity < 1.0
          css << "window.desktop-kit-window .surface:not(.active) { opacity: #{@unfocused_opacity}; }\n"
        end
      end
    end

    # :nodoc:
    # The rules that hold over the user's gtk.css, which a theme installed
    # there would otherwise undo: the background's `#opacity`, lost when the
    # theme paints the window itself, and no line between cards, whose gap
    # is the divider. Empty when neither applies. Apart from `#to_css`.
    def override_css : String
      String.build do |css|
        if @opacity < 1.0
          css << "window.desktop-kit-window { background-color: alpha(@window_bg_color, #{@opacity}); }\n"
        end
        if @cards
          css << "window.desktop-kit-window paned > separator { background: none; box-shadow: none; }\n"
        end
      end
    end
  end

  abstract class App
    @window_style = WindowStyle.new

    getter window_style : WindowStyle

    # Restyles the windows, the open ones included.
    def window_style=(style : WindowStyle) : WindowStyle
      @window_style = style
      UIThread.dispatch { load_runtime_style } if running?
      style
    end

    # Loads the runtime's own style sheet and that of `#window_style`.
    private def load_runtime_style : Nil
      # Provider ivar is `@runtime_style`: `@style` collided with a spec
      # subclass ivar (subclasses share the ivar namespace).
      C.gtk_css_provider_load_from_string(@runtime_style, Surface::STYLE + Window::STYLE + @window_style.to_css)
      C.gtk_css_provider_load_from_string(@override_style, @window_style.override_css)
    end
  end
end
