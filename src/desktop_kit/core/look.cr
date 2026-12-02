# src/desktop_kit/core/look.cr
module DesktopKit
  # The look of an application (`App#look`): its style sheet, appearance and
  # window style, and the colors of the desktop.
  #
  # ```
  # app.look.css = "window { font-size: 14pt; }"
  # app.look.appearance = :dark
  # app.look.window_style = DesktopKit::WindowStyle.new(cards: true, opacity: 0.85)
  # ```
  #
  # The setters are callable from any thread.
  class Look
    # The application style sheet, applied above the theme.
    getter css : String = ""

    # The requested appearance.
    getter appearance : Appearance = Appearance::System

    getter window_style : WindowStyle = WindowStyle.new

    # Returns the colors of the desktop's color scheme; empty before
    # startup and on a desktop that shares none.
    getter system_palette : SystemPalette = SystemPalette.new

    # The style providers: the application's sheet, the runtime's own with
    # the window style, and the window style's rules over the user's gtk.css.
    @sheet = Pointer(Void).null
    @runtime = Pointer(Void).null
    @override = Pointer(Void).null
    @dark_handler = 0_u64
    @accent_handler = 0_u64
    @palette_monitor = Pointer(Void).null

    # :nodoc:
    def initialize(@app : App, @scheme_changed : ColorScheme ->, @palette_changed : SystemPalette ->)
    end

    # Sets the application style sheet; parse errors are logged as warnings.
    def css=(css : String) : String
      @css = css
      UIThread.dispatch { load_css } if @app.running?
      css
    end

    def appearance=(appearance : Appearance) : Appearance
      @appearance = appearance
      UIThread.dispatch { apply_appearance } if @app.running?
      appearance
    end

    # Restyles the windows, the open ones included.
    def window_style=(style : WindowStyle) : WindowStyle
      @window_style = style
      UIThread.dispatch { load_window_style } if @app.running?
      style
    end

    # Loads the style sheets, applies the appearance and follows the
    # desktop's color scheme and palette. The setters dispatch only while
    # the application runs, so it has to run by now.
    protected def start : Nil
      @sheet = provider(C::STYLE_PROVIDER_PRIORITY_USER)
      Signals.connect(@sheet, "parsing-error", ->(section : Void*, error : Void*) { css_error(section, error) })
      # Application priority: the system theme and the user's gtk.css
      # restyle what the runtime style lays out. Only the rules of
      # WindowStyle#override_css go over them.
      @runtime = provider(C::STYLE_PROVIDER_PRIORITY_APPLICATION)
      @override = provider(C::STYLE_PROVIDER_PRIORITY_USER)
      load_window_style
      load_css
      apply_appearance
      # Appearance applied before connecting: no double color scheme report.
      @dark_handler = Signals.notify(C.adw_style_manager_get_default, "dark", -> { report_scheme })
      watch_system_palette
    end

    protected def stop : Nil
      Signals.disconnect(C.adw_style_manager_get_default, @dark_handler) unless @dark_handler == 0
      @dark_handler = 0_u64
      unwatch_system_palette
      @sheet = release(@sheet)
      @runtime = release(@runtime)
      @override = release(@override)
    end

    # Reports the color scheme in effect.
    protected def report_scheme : Nil
      dark = C.adw_style_manager_get_dark(C.adw_style_manager_get_default) != 0
      @scheme_changed.call(dark ? ColorScheme::Dark : ColorScheme::Light)
    end

    # Adds a style provider to the display at *priority*.
    private def provider(priority : UInt32) : Void*
      provider = C.gtk_css_provider_new
      C.gtk_style_context_add_provider_for_display(C.gdk_display_get_default, provider, priority)
      provider
    end

    # Takes *provider* off the display; returns the null pointer that
    # replaces it.
    private def release(provider : Void*) : Void*
      unless provider.null?
        C.gtk_style_context_remove_provider_for_display(C.gdk_display_get_default, provider)
        C.g_object_unref(provider)
      end
      Pointer(Void).null
    end

    private def load_css : Nil
      C.gtk_css_provider_load_from_string(@sheet, @css) unless @sheet.null?
    end

    # Loads the runtime's own style sheet and that of `#window_style`.
    private def load_window_style : Nil
      return if @runtime.null?
      C.gtk_css_provider_load_from_string(@runtime, Surface::STYLE + Window::STYLE + @window_style.to_css)
      C.gtk_css_provider_load_from_string(@override, @window_style.override_css)
    end

    private def apply_appearance : Nil
      scheme = case @appearance
               in .system? then C::AdwColorScheme::Default
               in .light?  then C::AdwColorScheme::ForceLight
               in .dark?   then C::AdwColorScheme::ForceDark
               end
      C.adw_style_manager_set_color_scheme(C.adw_style_manager_get_default, scheme)
    end

    # Reads the system palette and follows its changes: the accent color of
    # libadwaita and KDE's kdeglobals file.
    private def watch_system_palette : Nil
      @system_palette = SystemPalette.read
      @accent_handler = Signals.notify(C.adw_style_manager_get_default, "accent-color-rgba", -> { system_palette_changed })
      path = SystemPalette.kde_file || return
      file = C.g_file_new_for_path(path)
      error = Pointer(C::GError).null
      @palette_monitor = C.g_file_monitor_file(file, C::GFileMonitorFlags::None, nil, pointerof(error))
      C.g_object_unref(file)
      if @palette_monitor.null?
        Log.debug { "#{path}: #{GLibError.take(error).message}" } unless error.null?
        return
      end
      Signals.connect(@palette_monitor, "changed", ->(file : Void*, other : Void*, event : Int32) { system_palette_changed })
    end

    private def unwatch_system_palette : Nil
      Signals.disconnect(C.adw_style_manager_get_default, @accent_handler) unless @accent_handler == 0
      @accent_handler = 0_u64
      return if @palette_monitor.null?
      C.g_file_monitor_cancel(@palette_monitor)
      C.g_object_unref(@palette_monitor)
      @palette_monitor = Pointer(Void).null
    end

    private def system_palette_changed : Nil
      palette = SystemPalette.read
      return if palette == @system_palette
      @system_palette = palette
      @palette_changed.call(palette)
    end

    private def css_error(section : Void*, error : Void*) : Nil
      location = Native.take_string?(C.gtk_css_section_to_string(section))
      message = Native.string?(error.as(C::GError*).value.message)
      Log.warn { "css parsing failed at #{location}: #{message}" }
    end
  end

  abstract class App
    # The style sheet, appearance, window style and the desktop's colors.
    getter look : Look do
      Look.new(self, ->(scheme : ColorScheme) { on_color_scheme(scheme) },
        ->(palette : SystemPalette) { on_system_palette(palette) })
    end
  end
end
