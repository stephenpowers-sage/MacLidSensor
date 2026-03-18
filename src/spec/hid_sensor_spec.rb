# frozen_string_literal: true

require "spec_helper"

RSpec.describe LidAngleSensor::HidSensor do
  # These tests verify the class interface and error handling.
  # Actual hardware access is not testable in CI.

  context "on non-macOS platforms", if: !RUBY_PLATFORM.include?("darwin") do
    it "raises PlatformError" do
      expect { described_class.new }.to raise_error(LidAngleSensor::PlatformError)
    end
  end

  context "on macOS", if: RUBY_PLATFORM.include?("darwin") do
    describe "#initialize" do
      it "creates an instance without crashing" do
        # On machines without the sensor, available? will be false.
        sensor = described_class.new
        expect(sensor).to respond_to(:available?)
        expect(sensor).to respond_to(:lid_angle)
        expect(sensor).to respond_to(:close)
        sensor.close
      end
    end

    describe "#lid_angle" do
      it "raises SensorNotFoundError when sensor is not available" do
        sensor = described_class.new
        unless sensor.available?
          expect { sensor.lid_angle }.to raise_error(LidAngleSensor::SensorNotFoundError)
        end
        sensor.close
      end
    end

    describe "#close" do
      it "is idempotent" do
        sensor = described_class.new
        sensor.close
        sensor.close # should not raise
      end

      it "raises SensorReadError after close" do
        sensor = described_class.new
        sensor.close
        if sensor.respond_to?(:lid_angle)
          expect { sensor.lid_angle }.to raise_error(LidAngleSensor::Error)
        end
      end
    end
  end
end
