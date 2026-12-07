# Errors raised while reading the icon sprite at build time.

module UI
  module Icons
    # Base class for every icon-set error.
    class Error < Exception
    end

    # Raised when path data in the sprite cannot be read.
    class PathDataError < Error
    end

    # Raised when the sprite holds a tag, role or attribute the generator
    # does not know.
    class SpriteError < Error
    end
  end
end
