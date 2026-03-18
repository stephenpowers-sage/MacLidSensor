# frozen_string_literal: true

require "spec_helper"

RSpec.describe LidAngleSensor::ThereminAudioEngine do
  let(:engine) { described_class.new }

  describe "#initialize" do
    it "starts in a stopped state" do
      expect(engine).not_to be_running
    end

    it "initializes frequency to minimum" do
      expect(engine.current_frequency).to eq(LidAngleSensor::ThereminAudioEngine::MIN_FREQ)
    end

    it "initializes volume to base volume" do
      expect(engine.current_volume).to eq(LidAngleSensor::ThereminAudioEngine::BASE_VOLUME)
    end
  end

  describe "#start / #stop" do
    it "toggles running state" do
      engine.start
      expect(engine).to be_running

      engine.stop
      expect(engine).not_to be_running
    end
  end

  describe "#update" do
    before { engine.start }
    after { engine.stop }

    context "frequency mapping" do
      it "maps 0° to minimum frequency" do
        engine.update(angle: 0.0, velocity: 0.0)
        expect(engine.current_frequency).to be_within(0.1).of(LidAngleSensor::ThereminAudioEngine::MIN_FREQ)
      end

      it "maps MAX_ANGLE to maximum frequency" do
        engine.update(angle: LidAngleSensor::ThereminAudioEngine::MAX_ANGLE, velocity: 0.0)
        expect(engine.current_frequency).to be_within(0.1).of(LidAngleSensor::ThereminAudioEngine::MAX_FREQ)
      end

      it "increases frequency as angle increases" do
        freqs = [0.0, 30.0, 60.0, 90.0, 120.0].map do |a|
          engine.update(angle: a, velocity: 0.0)
          engine.current_frequency
        end

        freqs.each_cons(2) { |a, b| expect(b).to be > a }
      end

      it "clamps angles outside range" do
        engine.update(angle: -10.0, velocity: 0.0)
        expect(engine.current_frequency).to be_within(0.1).of(LidAngleSensor::ThereminAudioEngine::MIN_FREQ)

        engine.update(angle: 500.0, velocity: 0.0)
        expect(engine.current_frequency).to be_within(0.1).of(LidAngleSensor::ThereminAudioEngine::MAX_FREQ)
      end
    end

    context "volume mapping" do
      it "returns base volume when velocity is 0" do
        engine.update(angle: 90.0, velocity: 0.0)
        expect(engine.current_volume).to be_within(0.01).of(LidAngleSensor::ThereminAudioEngine::BASE_VOLUME)
      end

      it "adds velocity boost for slow movement" do
        engine.update(angle: 90.0, velocity: 3.0)
        expect(engine.current_volume).to be > LidAngleSensor::ThereminAudioEngine::BASE_VOLUME
      end

      it "caps volume at 1.0" do
        engine.update(angle: 90.0, velocity: 2.0)
        expect(engine.current_volume).to be <= 1.0
      end
    end
  end
end
