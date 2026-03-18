# frozen_string_literal: true

require "spec_helper"

RSpec.describe LidAngleSensor do
  it "has a version number" do
    expect(LidAngleSensor::VERSION).not_to be_nil
  end

  it "defines expected error classes" do
    expect(LidAngleSensor::SensorNotFoundError).to be < LidAngleSensor::Error
    expect(LidAngleSensor::SensorReadError).to be < LidAngleSensor::Error
    expect(LidAngleSensor::AudioError).to be < LidAngleSensor::Error
    expect(LidAngleSensor::PlatformError).to be < LidAngleSensor::Error
  end
end
