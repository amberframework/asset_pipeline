# `UI::Native::LoadedDataPages`: the writable data of the program and of the
# macOS libraries it has loaded, which the garbage collector scans for
# pointers.
#
# A program that shows an AppKit window loads about 930 libraries with about
# 27 MB of such data. Most of those pages are first read by the first
# collection, while the collector has stopped every thread: a page still in
# memory costs a page fault, and any other page a read from disk (2,392 disk
# reads made a 2 ms mark take 42 ms).
{% if flag?(:macos) %}
  module UI
    module Native
      # :nodoc:
      module LoadedDataPages
        lib LibDyldImages
          # `struct mach_header_64` (mach-o/loader.h).
          struct MachHeader
            magic : UInt32
            cpu_type : Int32
            cpu_subtype : Int32
            file_type : UInt32
            count_of_load_commands : UInt32
            size_of_load_commands : UInt32
            flags : UInt32
            reserved : UInt32
          end

          fun _dyld_image_count : UInt32
          fun _dyld_get_image_header(index : UInt32) : MachHeader*
          fun getsectiondata(header : MachHeader*, segment_name : LibC::Char*, section_name : LibC::Char*, size : LibC::ULong*) : UInt8*
          fun getpagesize : LibC::Int
        end

        # `MH_EXECUTE`: the program itself.
        PROGRAM_FILE_TYPE = 2_u32

        # `MH_DYLIB_IN_CACHE`: the library is part of macOS's shared cache.
        IN_SHARED_CACHE = 0x80000000_u32

        # The sections of `__DATA` in which the collector looks for pointers.
        SECTION_NAMES = {"__data", "__bss", "__common"}

        # Reads one byte of every page, so that the pages are in memory and
        # mapped, and returns the size of the data in bytes. The other threads
        # keep running. One risk remains: dyld(3) does not promise that the
        # list of images holds still, and a plug-in that another thread closes
        # between the lookup of its header and the read of the header's flags
        # would be read after it is gone. Three stress runs with 334,501 such
        # closings did not hit it.
        def self.read_all : UInt64
          page_size = LibDyldImages.getpagesize.to_u64
          total_bytes = 0_u64
          LibDyldImages._dyld_image_count.times do |index|
            header = LibDyldImages._dyld_get_image_header(index)
            next if header.null?
            next unless stays_loaded?(header.value.file_type, header.value.flags)
            SECTION_NAMES.each do |section_name|
              start = LibDyldImages.getsectiondata(header, "__DATA", section_name, out section_bytes)
              next if start.null?
              read_pages(start, section_bytes.to_u64, page_size)
              total_bytes += section_bytes
            end
          end
          total_bytes
        end

        # Whether an image is never unloaded, so that another thread can read
        # its data at any time: the program, and the libraries of the shared
        # cache. A plug-in or an app's own library may be closed meanwhile.
        def self.stays_loaded?(file_type : UInt32, flags : UInt32) : Bool
          file_type == PROGRAM_FILE_TYPE || flags.bits_set?(IN_SHARED_CACHE)
        end

        # Reads the first byte of the *byte_count* bytes at *start*, and the
        # first byte of each further page they reach. Returns the number of
        # bytes read.
        def self.read_pages(start : UInt8*, byte_count : UInt64, page_size : UInt64) : UInt32
          finish = start.address + byte_count
          address = start.address
          count_of_reads = 0_u32
          while address < finish
            byte = Pointer(UInt8).new(address).value
            # Tells the compiler the byte is used, so an optimized build
            # keeps the read.
            asm("" :: "r"(byte) :: "volatile")
            count_of_reads += 1
            address = (address // page_size + 1) * page_size
          end
          count_of_reads
        end
      end
    end
  end
{% end %}
