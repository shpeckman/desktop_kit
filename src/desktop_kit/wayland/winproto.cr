# src/desktop_kit/wayland/winproto.cr
module DesktopKit
  # :nodoc:
  # The Wayland extras of one realized window: no KWin frame,
  # background blur (`ext_background_effect_v1`, else KWin's
  # `org_kde_kwin_blur`) and urgency through `xdg_activation_v1`. `.attach` returns nil off Wayland. Use it on the
  # GTK thread only.
  class Winproto
    # The `org_kde_kwin_server_decoration` mode without any frame: GTK
    # does not announce one for an undecorated window, and KWin would
    # otherwise draw its own.
    private DECORATION_NONE = 0_u32

    # One rectangle of a blur region, in surface coordinates.
    record Slice, x : Int32, y : Int32, width : Int32, height : Int32

    # From this GTK version on, GTK binds `ext_background_effect_v1` for its
    # own surfaces, and a second object for the same surface is a protocol
    # error.
    GTK_BACKGROUND_EFFECT = {4, 23, 3}

    @decoration : Wayland::Proxy?
    @effect : Wayland::Proxy?
    @kde_blur : Wayland::Proxy?
    @token : Wayland::Proxy?
    @slices : Array(Slice)?

    # Returns the extras of the realized *window*, or nil when it is not on
    # Wayland.
    def self.attach(window : Widget) : Winproto?
      native = window.native || return
      surface = C.gtk_native_get_surface(native)
      return if surface.null?
      globals = Wayland.globals(window.display) || return
      wl_surface = Wayland.surface(surface) || return
      new(globals, native, surface, wl_surface)
    end

    def initialize(@globals : Wayland::Globals, @native : Widget, @surface : Void*, @wl_surface : Void*)
      @decoration = @globals.decoration.try(&.create(Wayland::DECORATION_MANAGER_CREATE, :decoration,
        Wayland::NEW_ID, @wl_surface))
      @decoration.try(&.request(Wayland::DECORATION_REQUEST_MODE, DECORATION_NONE))
      unless gtk_background_effect?
        @effect = @globals.background_effect.try(&.create(Wayland::EFFECT_MANAGER_GET, :background_effect,
          Wayland::NEW_ID, @wl_surface))
      end
    end

    # Sets the blur region behind the window, or clears it unless
    # *enabled*.
    def sync_blur(enabled : Bool) : Nil
      return unless blur?
      unless enabled
        clear_blur if @slices
        @slices = nil
        return
      end
      slices = blur_region
      return if slices == @slices
      region = Wayland::Proxy.new(Wayland.request(@globals.compositor, Wayland::COMPOSITOR_CREATE_REGION,
        {Wayland::NEW_ID}, created: :region), :region)
      slices.each { |slice| region.request(Wayland::REGION_ADD, slice.x, slice.y, slice.width, slice.height) }
      blur(region)
      region.destroy(Wayland::REGION_DESTROY)
      @slices = slices
    end

    # Asks the compositor for the user's attention through an activation
    # token, or withdraws a pending request.
    def urgent=(urgent : Bool) : Bool
      @token.try(&.destroy(Wayland::TOKEN_DESTROY))
      @token = nil
      activation = @globals.activation
      return urgent unless urgent && activation
      token = activation.create(Wayland::ACTIVATION_GET_TOKEN, :activation_token, Wayland::NEW_ID)
      token.request(Wayland::TOKEN_SET_SURFACE, @wl_surface)
      token.listen do |opcode, args|
        next unless opcode == Wayland::TOKEN_DONE
        activation.request(Wayland::ACTIVATION_ACTIVATE, String.new(args[0].s), @wl_surface)
        token.destroy(Wayland::TOKEN_DESTROY)
        @token = nil if @token.same?(token)
      end
      token.request(Wayland::TOKEN_COMMIT)
      @token = token
      urgent
    end

    # Destroys the protocol objects before the surface goes away.
    def release : Nil
      @token.try(&.destroy(Wayland::TOKEN_DESTROY))
      @effect.try(&.destroy(Wayland::EFFECT_DESTROY))
      @kde_blur.try(&.destroy(Wayland::KDE_BLUR_RELEASE))
      @decoration.try(&.destroy(Wayland::DECORATION_RELEASE))
      @token = @effect = @kde_blur = @decoration = nil
    end

    # The `ext_background_effect_v1` object, while the compositor blurs
    # through it.
    private def effect : Wayland::Proxy?
      @effect if @globals.blur?
    end

    private def blur? : Bool
      !effect.nil? || !@globals.kde_blur.nil?
    end

    # Blurs *region* through the standard protocol, else through KWin's,
    # whose object is replaced with each region until `#clear_blur`. Both
    # take effect with the surface's next commit.
    private def blur(region : Wayland::Proxy) : Nil
      if effect = self.effect
        effect.request(Wayland::EFFECT_SET_BLUR_REGION, region)
      elsif manager = @globals.kde_blur
        # KWin (6.5) re-reads the region only when the surface gets a new
        # blur object: a new region on the old object goes unseen, and a
        # resized window keeps blurring its old area.
        blur = manager.create(Wayland::KDE_BLUR_MANAGER_CREATE, :kde_blur, Wayland::NEW_ID, @wl_surface)
        blur.request(Wayland::KDE_BLUR_SET_REGION, region)
        blur.request(Wayland::KDE_BLUR_COMMIT)
        @kde_blur.try(&.destroy(Wayland::KDE_BLUR_RELEASE))
        @kde_blur = blur
      end
    end

    private def clear_blur : Nil
      if effect = self.effect
        effect.request(Wayland::EFFECT_SET_BLUR_REGION, nil)
      elsif manager = @globals.kde_blur
        manager.request(Wayland::KDE_BLUR_MANAGER_UNSET, @wl_surface)
        @kde_blur.try(&.destroy(Wayland::KDE_BLUR_RELEASE))
        @kde_blur = nil
      end
    end

    # The window's blur region: the surface minus GTK's shadow. The
    # standard protocol takes it in surface coordinates; KWin's reads it
    # from the window geometry's corner, inside the shadow.
    private def blur_region : Array(Slice)
      x = y = 0.0
      C.gtk_native_get_surface_transform(@native, pointerof(x), pointerof(y))
      width = C.gdk_surface_get_width(@surface) - 2 * x.to_i
      height = C.gdk_surface_get_height(@surface) - 2 * y.to_i
      return [] of Slice if width <= 0 || height <= 0
      origin_x, origin_y = effect ? {x.to_i, y.to_i} : {0, 0}
      [Slice.new(origin_x, origin_y, width, height)]
    end

    private def gtk_background_effect? : Bool
      version = {C.gtk_get_major_version.to_i, C.gtk_get_minor_version.to_i, C.gtk_get_micro_version.to_i}
      (version <=> GTK_BACKGROUND_EFFECT) >= 0
    end
  end
end
