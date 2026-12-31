# frozen_string_literal: true

require_relative "freight_freight"

module BrasilInterface
  # freight: the minimum price of a full-load truck trip, by the ANTT table in force on the day (freight.R1 to R7).
  module Freight
    # The trip `calculate` takes. `distance_km` and `empty_return_km` are text, like "300" or "123.4" (freight.R2).
    # `axles` counts every axle of the vehicle combination (freight.R4). `empty_return_km` is the distance of the empty
    # return, when its payment is due.
    class FreightInput < Data.define(:date, :table, :cargo, :axles, :distance_km, :empty_return_km)
      def initialize(date:, table:, cargo:, axles:, distance_km:, empty_return_km: nil)
        super
      end
    end

    # What `calculate` returns: the floor in reais, the distance (ccd) and loading (cc) coefficients, the axle column
    # used, which can differ from the count asked (freight.R4), and the official act of the table with its days.
    FreightResult = Data.define(:floor, :ccd, :cc, :axles, :act, :valid_from, :valid_until)

    FN = "freight.calculate"
    DISTANCE = /\A(?<whole>[0-9]{1,6})(?:\.(?<places>[0-9]{1,3}))?\z/
    # One cent, in the unit of the exact sum: 0.001 km x R$ 0.0001 x 0.01.
    CENT = 10_000_000

    module_function

    # Return the minimum floor of a trip and the coefficients used (freight.R3, freight.R6). The toll is not part of it
    # and is paid on top. Raises invalid_input for a bad date, out_of_range for a day with no official table in this
    # version, invalid_argument for any other bad field.
    def calculate(fields)
      raise Error.bad_argument(FN, "fields", "freight.R1", "fields must be a FreightInput") unless fields.is_a?(FreightInput)

      day = IsoDate.parse_day(fields.date)
      raise Error.new(:invalid_input, FN, "freight.R1", "#{FN}: date is not a real YYYY-MM-DD day") if day.nil?

      loaded = metres_of(fields.distance_km)
      raise Error.bad_argument(FN, "distanceKm", "freight.R2", "distanceKm must be above zero, like 123.4") if loaded.nil? || loaded.zero?

      empty = fields.empty_return_km.nil? ? 0 : metres_of(fields.empty_return_km)
      raise Error.bad_argument(FN, "emptyReturnKm", "freight.R2", "emptyReturnKm must be like 123.4") if empty.nil?

      valid_from, valid_until, act, _, _, column, ccd, cc = row_for(IsoDate.iso_date(day), fields)
      sum = (loaded * 100 + empty * 92) * ccd.delete(".").to_i + cc.delete(".").to_i * CENT
      reais, cents = ((sum + CENT / 2) / CENT).divmod(100)
      FreightResult.new(floor: "#{reais}.#{cents.to_s.rjust(2, "0")}", ccd:, cc:, axles: column.to_i, act:, valid_from:, valid_until:)
    end

    # A distance in metres (freight.R2), or nil when it is not one.
    def metres_of(value)
      match = DISTANCE.match(Normalise.text(value).to_s)
      "#{match[:whole]}#{match[:places].to_s.ljust(3, "0")}".to_i if match
    end

    # The coefficients in force on `date` for the vehicle and the cargo (freight.R3 to R5).
    def row_for(date, fields)
      in_force = Tables::FREIGHT_FREIGHT.select { |row| date.between?(row[0], row[1]) }
      raise Error.new(:out_of_range, FN, "freight.R3", "#{FN}: no official table for this date in this version") if in_force.empty?

      axles = fields.axles
      raise Error.bad_argument(FN, "axles", "freight.R4", "axles must be a whole number, 2 or more") unless axles.is_a?(Integer) && axles >= 2

      of_table = in_force.select { |row| row[3] == fields.table }
      raise Error.bad_argument(FN, "table", "freight.R5", "table must be A, B, C or D") if of_table.empty?

      of_cargo = of_table.select { |row| row[4] == fields.cargo }
      raise Error.bad_argument(FN, "cargo", "freight.R5", "unknown cargo type") if of_cargo.empty?

      # From fewer to more axles: the last column up to the count asked, or else the first one (freight.R4).
      of_cargo.reverse.find { |row| row[5].to_i <= axles } || of_cargo.fetch(0)
    end

    private_class_method :metres_of, :row_for
    private_constant :FN, :DISTANCE, :CENT
  end
end
