# frozen_string_literal: true

require "ffi"

module LidAngleSensor
  # FFI bindings to macOS IOKit HID framework for reading the lid angle sensor.
  #
  # IMPORTANT: This uses the same undocumented Apple HID device as the
  # Objective-C implementation (VID=0x05AC, PID=0x8104, UsagePage=0x0020,
  # Usage=0x008A). This is NOT a public Apple API and may break across
  # macOS versions or hardware revisions.
  #
  # Security notes:
  #   - Requires running OUTSIDE the App Sandbox (IOKit HID access).
  #   - No elevated privileges required (reads only; no root needed).
  #   - The app must be allowed through Gatekeeper if distributed unsigned.
  module IOKit
    extend FFI::Library

    ffi_lib "/System/Library/Frameworks/IOKit.framework/IOKit"

    # IOKit return type
    typedef :int, :io_return

    # kCFAllocatorDefault = NULL
    # kIOHIDOptionsTypeNone = 0
    IOKIT_OPTIONS_NONE = 0

    # HID report types
    REPORT_TYPE_FEATURE = 2 # kIOHIDReportTypeFeature

    # IOHIDManager functions
    attach_function :IOHIDManagerCreate,
                    [:pointer, :uint32],
                    :pointer  # IOHIDManagerRef
    attach_function :IOHIDManagerOpen,
                    [:pointer, :uint32],
                    :io_return
    attach_function :IOHIDManagerClose,
                    [:pointer, :uint32],
                    :io_return
    attach_function :IOHIDManagerSetDeviceMatching,
                    [:pointer, :pointer],
                    :void
    attach_function :IOHIDManagerCopyDevices,
                    [:pointer],
                    :pointer  # CFSetRef

    # IOHIDDevice functions
    attach_function :IOHIDDeviceOpen,
                    [:pointer, :uint32],
                    :io_return
    attach_function :IOHIDDeviceClose,
                    [:pointer, :uint32],
                    :io_return
    attach_function :IOHIDDeviceGetReport,
                    [:pointer, :uint32, :long, :pointer, :pointer],
                    :io_return

    # CoreFoundation helpers
    ffi_lib "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"

    attach_function :CFSetGetCount, [:pointer], :long
    attach_function :CFSetGetValues, [:pointer, :pointer], :void
    attach_function :CFRelease, [:pointer], :void
    attach_function :CFRetain, [:pointer], :pointer

    # CFDictionary creation for HID matching
    attach_function :CFDictionaryCreateMutable,
                    [:pointer, :long, :pointer, :pointer],
                    :pointer
    attach_function :CFDictionaryAddValue,
                    [:pointer, :pointer, :pointer],
                    :void
    attach_function :CFNumberCreate,
                    [:pointer, :int, :pointer],
                    :pointer

    # CFSTR-equivalent
    attach_function :CFStringCreateWithCString,
                    [:pointer, :string, :uint32],
                    :pointer

    # CFNumber types
    CF_NUMBER_INT_TYPE = 9 # kCFNumberIntType

    # The matching keys IOHIDManager expects
    MATCHING_KEYS = {
      "VendorID"  => 0x05AC,
      "ProductID" => 0x8104,
      "UsagePage" => 0x0020,
      "Usage"     => 0x008A
    }.freeze

    # Build a CFDictionary matching filter for the lid angle sensor HID device.
    def self.build_matching_dict
      # Use kCFTypeDictionaryKeyCallBacks and kCFTypeDictionaryValueCallBacks
      # We pass NULL for allocator (kCFAllocatorDefault) and default callbacks
      dict = CFDictionaryCreateMutable(nil, 0,
        FFI::Pointer.new(FFI.find_type(:pointer).size,
          _kcf_type_dictionary_key_callbacks_ptr),
        FFI::Pointer.new(FFI.find_type(:pointer).size,
          _kcf_type_dictionary_value_callbacks_ptr))

      MATCHING_KEYS.each do |key, value|
        cf_key = CFStringCreateWithCString(nil, key, 0x0600) # kCFStringEncodingUTF8
        int_buf = FFI::MemoryPointer.new(:int)
        int_buf.write_int(value)
        cf_value = CFNumberCreate(nil, CF_NUMBER_INT_TYPE, int_buf)
        CFDictionaryAddValue(dict, cf_key, cf_value)
      end

      dict
    end

    # Retrieve kCFTypeDictionaryKeyCallBacks address
    def self._kcf_type_dictionary_key_callbacks_ptr
      @_key_cb ||= begin
        lib = FFI::DynamicLibrary.open(
          "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation",
          FFI::DynamicLibrary::RTLD_LAZY
        )
        lib.find_symbol("kCFTypeDictionaryKeyCallBacks").address
      end
    end

    # Retrieve kCFTypeDictionaryValueCallBacks address
    def self._kcf_type_dictionary_value_callbacks_ptr
      @_val_cb ||= begin
        lib = FFI::DynamicLibrary.open(
          "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation",
          FFI::DynamicLibrary::RTLD_LAZY
        )
        lib.find_symbol("kCFTypeDictionaryValueCallBacks").address
      end
    end
  end

  # High-level wrapper around the IOKit HID sensor.
  #
  # Usage:
  #   sensor = HidSensor.new
  #   if sensor.available?
  #     puts sensor.lid_angle
  #   end
  #   sensor.close
  class HidSensor
    include Logging

    # Indicates whether the sensor was found and opened successfully.
    attr_reader :available

    alias available? available

    def initialize
      raise PlatformError, "HidSensor requires macOS" unless macos?

      @device = nil
      @manager = nil
      @available = false
      @closed = false
      discover_and_open
    end

    # Read the current lid angle in degrees.
    # Returns Float (0.0–360.0) on success.
    # Raises SensorReadError on failure.
    def lid_angle
      raise SensorNotFoundError, "Sensor not available" unless @available
      raise SensorReadError, "Sensor has been closed" if @closed

      report = FFI::MemoryPointer.new(:uint8, 8)
      report_length = FFI::MemoryPointer.new(:long)
      report_length.write_long(8)

      result = IOKit.IOHIDDeviceGetReport(
        @device,
        IOKit::REPORT_TYPE_FEATURE, # kIOHIDReportTypeFeature
        1,                          # Report ID 1
        report,
        report_length
      )

      actual_length = report_length.read_long

      if result != 0 || actual_length < 3
        logger.error("Failed to read HID report (result=#{result}, length=#{actual_length})")
        raise SensorReadError, "HID report read failed (IOReturn=#{result})"
      end

      bytes = report.read_array_of_uint8(actual_length)
      raw_value = (bytes[2] << 8) | bytes[1] # 16-bit LE, skip report ID byte
      angle = raw_value.to_f

      # Validate range — sensor should report 0–36000 centidegrees (0–360°)
      if angle < 0 || angle > 36_000
        logger.warn("Sensor returned out-of-range value: #{angle}")
      end

      angle
    end

    # Release the HID device and manager.
    def close
      return if @closed

      if @device && !@device.null?
        IOKit.IOHIDDeviceClose(@device, IOKit::IOKIT_OPTIONS_NONE)
        IOKit.CFRelease(@device)
        logger.info("HID sensor device closed")
      end

      # Close the manager AFTER closing the device
      if @manager && !@manager.null?
        IOKit.IOHIDManagerClose(@manager, IOKit::IOKIT_OPTIONS_NONE)
        IOKit.CFRelease(@manager)
        logger.debug("IOHIDManager closed")
      end

      @device = nil
      @manager = nil
      @available = false
      @closed = true
    end

    private

    def macos?
      RUBY_PLATFORM.include?("darwin")
    end

    # Discover the lid angle sensor HID device and open it.
    # IMPORTANT: The IOHIDManager must remain alive for the device to stay
    # usable. Closing the manager implicitly invalidates all devices opened
    # through it, regardless of CFRetain.
    def discover_and_open
      @manager = IOKit.IOHIDManagerCreate(nil, IOKit::IOKIT_OPTIONS_NONE)
      if @manager.nil? || @manager.null?
        logger.error("Failed to create IOHIDManager")
        @manager = nil
        return
      end

      ret = IOKit.IOHIDManagerOpen(@manager, IOKit::IOKIT_OPTIONS_NONE)
      unless ret == 0
        logger.error("Failed to open IOHIDManager (IOReturn=#{ret})")
        IOKit.CFRelease(@manager)
        @manager = nil
        return
      end

      matching = IOKit.build_matching_dict
      IOKit.IOHIDManagerSetDeviceMatching(@manager, matching)
      devices_set = IOKit.IOHIDManagerCopyDevices(@manager)

      if devices_set.nil? || devices_set.null?
        logger.warn("No matching HID devices found")
        cleanup_manager!
        return
      end

      count = IOKit.CFSetGetCount(devices_set)
      logger.info("Found #{count} matching HID device(s)")

      if count > 0
        ptrs = FFI::MemoryPointer.new(:pointer, count)
        IOKit.CFSetGetValues(devices_set, ptrs)

        count.times do |i|
          test_device = ptrs.get_pointer(i * FFI.type_size(:pointer))
          next if test_device.null?

          open_result = IOKit.IOHIDDeviceOpen(test_device, IOKit::IOKIT_OPTIONS_NONE)
          unless open_result == 0
            logger.debug("Device #{i} failed to open (IOReturn=#{open_result})")
            next
          end

          # Probe the device with a test read
          test_report = FFI::MemoryPointer.new(:uint8, 8)
          test_length = FFI::MemoryPointer.new(:long)
          test_length.write_long(8)

          read_result = IOKit.IOHIDDeviceGetReport(
            test_device,
            IOKit::REPORT_TYPE_FEATURE,
            1,
            test_report,
            test_length
          )

          if read_result == 0 && test_length.read_long >= 3
            # Found a working device — keep it open.
            # We retain the device ref and leave the manager alive;
            # closing the manager would invalidate the device.
            @device = IOKit.CFRetain(test_device)
            @available = true
            logger.info("Successfully found working lid angle sensor (device #{i})")
            break
          else
            logger.debug("Device #{i} probe failed (result=#{read_result}, length=#{test_length.read_long})")
            IOKit.IOHIDDeviceClose(test_device, IOKit::IOKIT_OPTIONS_NONE)
          end
        end
      end

      IOKit.CFRelease(devices_set)

      # If no device was found, clean up the manager now
      cleanup_manager! unless @available
    end

    def cleanup_manager!
      if @manager && !@manager.null?
        IOKit.IOHIDManagerClose(@manager, IOKit::IOKIT_OPTIONS_NONE)
        IOKit.CFRelease(@manager)
      end
      @manager = nil
    end
  end
end
