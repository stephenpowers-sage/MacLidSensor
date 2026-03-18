# frozen_string_literal: true

require_relative "lid_angle_sensor/version"
require_relative "lid_angle_sensor/logging"
require_relative "lid_angle_sensor/hid_sensor"
require_relative "lid_angle_sensor/angle_processor"
require_relative "lid_angle_sensor/creak_audio_engine"
require_relative "lid_angle_sensor/theremin_audio_engine"
require_relative "lid_angle_sensor/cli"

module LidAngleSensor
  class Error < StandardError; end
  class SensorNotFoundError < Error; end
  class SensorReadError < Error; end
  class AudioError < Error; end
  class PlatformError < Error; end
end
