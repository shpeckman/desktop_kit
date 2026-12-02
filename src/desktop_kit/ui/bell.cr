# src/desktop_kit/ui/bell.cr
module DesktopKit
  # What `Surface#ring_bell` does (`Ringer#bell`).
  @[Flags]
  enum Bell
    # Beeps through the display server.
    System
    # Plays `Ringer#sound`.
    Audio
    # Marks the tab and the window as needing attention.
    Attention
    # Puts a bell before the tab title.
    Title
    # Draws a border around the surface.
    Border
  end

  # The bell of an application (`App#ringer`): what ringing a surface's bell
  # does and the sound it plays.
  #
  # ```
  # app.ringer.bell = DesktopKit::Bell::Audio | DesktopKit::Bell::Border
  # app.ringer.sound = Path["/usr/share/sounds/freedesktop/stereo/bell.oga"]
  # ```
  class Ringer
    # What ringing a surface's bell does.
    property bell : Bell = Bell::System | Bell::Attention | Bell::Title

    # The sound file `Bell::Audio` plays.
    property sound : Path? = nil

    # The volume of `#sound`, from 0 to 1.
    getter volume : Float64 = 0.5

    @media = Pointer(Void).null
    @media_path : Path? = nil

    # Sets the volume of `#sound`, clamped to 0..1.
    def volume=(volume : Float64) : Float64
      @volume = volume.clamp(0.0, 1.0)
    end

    # Plays `#sound` from the start; does nothing without one.
    protected def play : Nil
      # Plays even while the surface is focused.
      path = @sound || return
      unless @media_path == path
        stop
        media = C.gtk_media_file_new_for_filename(path.to_s)
        Signals.notify(media, "error", -> { failed(media, path) })
        # Checked once now too: the media backend may fail inside the
        # constructor, before the handler exists.
        failed(media, path)
        @media = media
        @media_path = path
      end
      C.gtk_media_stream_set_volume(@media, @volume)
      C.gtk_media_stream_seek(@media, 0)
      C.gtk_media_stream_play(@media)
    end

    # Lets go of the loaded sound.
    protected def stop : Nil
      C.g_object_unref(@media) unless @media.null?
      @media = Pointer(Void).null
      @media_path = nil
    end

    private def failed(media : Void*, path : Path) : Nil
      error = C.gtk_media_stream_get_error(media)
      return if error.null?
      Log.warn { "bell sound #{path}: #{Native.string?(error.value.message)}" }
    end
  end

  abstract class App
    # What a ringing bell does and the sound it plays.
    getter ringer : Ringer { Ringer.new }
  end
end
