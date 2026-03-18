# frozen_string_literal: true

require_relative "lib/lid_angle_sensor/version"

Gem::Specification.new do |spec|
  spec.name          = "lid_angle_sensor"
  spec.version       = LidAngleSensor::VERSION
  spec.authors       = ["Sam Gold"]
  spec.summary       = "Read the MacBook lid angle sensor and play responsive audio"
  spec.description   = "A Ruby CLI tool that reads the MacBook lid angle HID sensor " \
                        "via IOKit FFI bindings and plays creak or theremin audio in response."
  spec.homepage      = "https://github.com/samhenrigold/LidAngleSensor"
  spec.license       = "MIT"
  spec.required_ruby_version = ">= 3.1.0"
  spec.platform      = "ruby"

  spec.files         = Dir["lib/**/*.rb", "bin/*", "assets/*", "README.md", "LICENSE"]
  spec.bindir        = "bin"
  spec.executables   = ["lid_angle_sensor"]
  spec.require_paths = ["lib"]

  spec.add_dependency "ffi", "~> 1.16"

  spec.metadata["rubygems_mfa_required"] = "true"
end
