module UI
  # How soon an image downloads compared with the page's other requests.
  # Mark the one image that matters most (the hero, the page's largest
  # paint) `High`; marking every image high cancels the benefit.
  #
  # ```
  # UI::Image.new("/hero.jpg").tap { |hero| hero.load_priority = UI::LoadPriority::High }
  # ```
  #
  # - Web: `fetchpriority="high"` with `loading="eager"`, or
  #   `fetchpriority="low"` with `loading="lazy"`.
  # - macOS and iOS: a `UI::AsyncImage` loads its URL with `URLSession`, and the
  #   task's `priority` is `URLSessionTask.highPriority` or `lowPriority`. A
  #   bundled `UI::Image` loads from disk, so it has nothing to prioritize.
  # - Linux (libsoup, documented): `SOUP_MESSAGE_PRIORITY_HIGH` / `_LOW`.
  enum LoadPriority
    # The platform decides (the default).
    Automatic
    # Load before other images: the hero image.
    High
    # Load after everything else: images below the fold.
    Low

    # The HTML `fetchpriority` value, or nil to leave it unset.
    def fetch_priority_attribute : String?
      case self
      in .automatic? then nil
      in .high?      then "high"
      in .low?       then "low"
      end
    end

    # The HTML `loading` value, or nil to leave it unset.
    def loading_attribute : String?
      case self
      in .automatic? then nil
      in .high?      then "eager"
      in .low?       then "lazy"
      end
    end

    # The `URLSessionTask.priority` the native image loader uses (0.0 to 1.0).
    def url_session_priority : Float32
      case self
      in .automatic? then 0.5_f32
      in .high?      then 0.75_f32
      in .low?       then 0.25_f32
      end
    end
  end
end
