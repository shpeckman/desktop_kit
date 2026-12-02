# src/desktop_kit/desktop/system_palette.cr
module DesktopKit
  # The colors of the desktop's color scheme by the role they play, as
  # `Look#system_palette` holds them; a role the desktop does not share is
  # missing.
  struct SystemPalette
    # What a color of the desktop's scheme is for.
    enum Role
      # Background of views: text, lists.
      Background
      # Normal text.
      Foreground
      # Text of less importance.
      Inactive
      # Text of an active or hovered element.
      Active
      # Links.
      Link
      # Visited links.
      Visited
      # Errors and destructive actions.
      Negative
      # Warnings.
      Neutral
      # Success.
      Positive
      # The accent: focus rings, highlighted controls.
      Accent
      # Background of selected items.
      SelectionBackground
      # Text of selected items.
      SelectionForeground
    end

    # Where KDE's kdeglobals keeps each role: its group and key.
    private KDE = {
      Role::Background          => {"Colors:View", "BackgroundNormal"},
      Role::Foreground          => {"Colors:View", "ForegroundNormal"},
      Role::Inactive            => {"Colors:View", "ForegroundInactive"},
      Role::Active              => {"Colors:View", "ForegroundActive"},
      Role::Link                => {"Colors:View", "ForegroundLink"},
      Role::Visited             => {"Colors:View", "ForegroundVisited"},
      Role::Negative            => {"Colors:View", "ForegroundNegative"},
      Role::Neutral             => {"Colors:View", "ForegroundNeutral"},
      Role::Positive            => {"Colors:View", "ForegroundPositive"},
      Role::Accent              => {"Colors:View", "DecorationFocus"},
      Role::SelectionBackground => {"Colors:Selection", "BackgroundNormal"},
      Role::SelectionForeground => {"Colors:Selection", "ForegroundNormal"},
    }

    @colors : Hash(Role, Color)

    # Returns a palette of *colors*.
    def initialize(@colors : Hash(Role, Color) = {} of Role => Color)
    end

    # Returns the color of *role*, nil when the desktop shares none.
    def []?(role : Role) : Color?
      @colors[role]?
    end

    def empty? : Bool
      @colors.empty?
    end

    # Calls the block with each role of the palette and its color.
    def each(& : Role, Color ->) : Nil
      @colors.each { |role, color| yield role, color }
    end

    def ==(other : SystemPalette) : Bool
      @colors == other.@colors
    end

    # :nodoc:
    # The kdeglobals file of a KDE Plasma session, nil elsewhere.
    def self.kde_file : String?
      return unless ENV["XDG_CURRENT_DESKTOP"]?.try(&.split(':').includes?("KDE"))
      File.join(ENV["XDG_CONFIG_HOME"]?.presence || File.join(Path.home.to_s, ".config"), "kdeglobals")
    end

    # :nodoc:
    # Reads the palette: libadwaita's accent color, then the colors of
    # KDE's kdeglobals over it. Needs libadwaita initialized.
    def self.read : SystemPalette
      colors = {} of Role => Color
      manager = C.adw_style_manager_get_default
      if C.adw_style_manager_get_system_supports_accent_colors(manager) != 0
        rgba = C.adw_style_manager_get_accent_color_rgba(manager)
        unless rgba.null?
          c = rgba.value
          colors[Role::Accent] = Color.new(c.red.to_f64, c.green.to_f64, c.blue.to_f64, c.alpha.to_f64)
          C.gdk_rgba_free(rgba)
        end
      end
      kde_file.try { |path| read_kde(path, colors) }
      new(colors)
    end

    private def self.read_kde(path : String, colors : Hash(Role, Color)) : Nil
      return unless File.file?(path)
      values = {} of {String, String} => String
      group = ""
      File.each_line(path) do |line|
        line = line.strip
        if line.starts_with?('[') && line.ends_with?(']')
          group = line[1...-1]
        else
          key, eq, value = line.partition('=')
          values[{group, key.strip}] = value.strip unless eq.empty?
        end
      end
      KDE.each do |role, place|
        values[place]?.try { |text| kde_color(text) }.try { |color| colors[role] = color }
      end
    rescue IO::Error
    end

    # The color of a kdeglobals value: `r,g,b` or `r,g,b,a`, 0-255 each.
    private def self.kde_color(text : String) : Color?
      parts = text.split(',').compact_map { |part| part.strip.to_i? }
      return unless parts.size.in?(3, 4) && parts.size == text.count(',') + 1
      Color.new(parts[0] / 255, parts[1] / 255, parts[2] / 255, (parts[3]? || 255) / 255)
    end
  end
end
