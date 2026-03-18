# frozen_string_literal: true

require "logger"

module LidAngleSensor
  # Shared logging facility. Defaults to STDOUT at INFO level.
  # Set LID_ANGLE_LOG_LEVEL env var to DEBUG / WARN / ERROR to adjust.
  module Logging
    def self.logger
      @logger ||= build_logger
    end

    def self.build_logger
      log = Logger.new($stdout)
      log.progname = "LidAngleSensor"
      log.level = ENV.fetch("LID_ANGLE_LOG_LEVEL", "INFO")
                     .upcase
                     .then { |l| Logger.const_get(l) rescue Logger::INFO }
      log.formatter = proc do |severity, datetime, progname, msg|
        "[#{progname}][#{severity}] #{datetime.strftime('%H:%M:%S.%L')} #{msg}\n"
      end
      log
    end

    # Convenience: include this module to get a `logger` instance method.
    def logger
      Logging.logger
    end
  end
end
