# frozen_string_literal: true

module Ract
  # Carries the request into an `async def`: Current attributes, time zone and
  # locale. Gives the database connection back when the work ends.
  module RailsContext
    def self.call(work)
      attributes = current_attributes
      zone = Time.zone
      locale = I18n.locale

      lambda do
        attributes.each { |current, values| current.instance.attributes = values }
        Time.zone = zone

        I18n.with_locale(locale, &work)
      ensure
        release_connections
      end
    end

    def self.current_attributes
      ActiveSupport::CurrentAttributes.descendants.select(&:name).to_h { |current| [current, current.attributes] }
    end
    private_class_method :current_attributes

    def self.release_connections
      ActiveRecord::Base.connection_handler.clear_active_connections!(:all) if defined?(ActiveRecord::Base)
    end
    private_class_method :release_connections
  end

  class Railtie < ::Rails::Railtie
    initializer('ract.context') { Ract.context = RailsContext }
  end
end
