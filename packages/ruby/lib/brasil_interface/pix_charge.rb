# frozen_string_literal: true

module BrasilInterface
  # Pix charge: the JSON body that creates a charge in the Pix API (pixCharge.R1 to R19). It sends nothing.
  module PixCharge
    # The fields `build_immediate` takes (pixCharge.R4 to R9). Absent and nil optional fields are nil.
    class ImmediateChargeInput < Data.define(:receiver, :amount, :payer_tax_id, :payer_name, :expiration, :message)
      def initialize(receiver:, amount:, payer_tax_id: nil, payer_name: nil, expiration: nil, message: nil)
        super
      end
    end

    # The fields `build_due` takes (pixCharge.R4 to R15). Absent and nil optional fields are nil.
    class DueChargeInput < Data.define(:receiver, :amount, :due_date, :payer_tax_id, :payer_name, :validity_days,
      :fine_type, :fine_value, :interest_type, :interest_value, :rebate_type, :rebate_value, :discount_type,
      :discount_value, :discount_date, :message)
      def initialize(receiver:, amount:, due_date:, payer_tax_id:, payer_name:, validity_days: nil, fine_type: nil,
        fine_value: nil, interest_type: nil, interest_value: nil, rebate_type: nil, rebate_value: nil,
        discount_type: nil, discount_value: nil, discount_date: nil, message: nil)
        super
      end
    end

    TXID = /\A[0-9A-Za-z]{26,35}\z/ # R1
    MONEY = /\A(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?\z/ # R5
    SECONDS = /\A[0-9]{1,10}\z/ # R8
    MAX_SECONDS = 2_147_483_647 # R8
    STANDARD_EXPIRATION = 86_400 # R8: one day
    DAYS = /\A[0-9]{1,4}\z/ # R11
    STANDARD_VALIDITY = 30 # R11
    CONTROL = /[\u0000-\u001F\u007F-\u009F]/ # R2
    HUNDRED = 10_000 # 100 percent, in hundredths

    # Reads the fields of a charge in the order of its type, and raises at the first wrong one (pixCharge.R3).
    class Reader
      def initialize(fn, klass, fields)
        raise Error.bad_argument(fn, "fields", "pixCharge.R3", "fields must be a record") unless fields.is_a?(klass)

        @fn = fn
        @given = fields.to_h.transform_keys { |name| Wire.camel(name) }
      end

      def bad!(name, rule)
        raise Error.bad_argument(@fn, name, "pixCharge.#{rule}", "bad #{name}")
      end

      # The text of a field, or nil when it is absent. A value that is not text breaks R3.
      def optional(name)
        value = @given[name]
        return nil if value.nil?

        Normalise.text(value) || bad!(name, "R3")
      end

      def required(name)
        optional(name) || bad!(name, "R3")
      end

      # The receiver, a Pix key that pixKey accepts, trimmed and quoted (R4).
      def receiver
        text = Normalise.trim(required("receiver")) || bad!("receiver", "R4")
        bad!("receiver", "R4") unless PixKey.valid?(text)

        quote(text)
      end

      # The amount in hundredths, above zero (R5).
      def positive(name, rule, text)
        cents(text) || bad!(name, rule)
      end

      # A whole number of seconds or days, or `standard` when absent.
      def whole(name, rule, shape, standard)
        text = optional(name)
        return standard if text.nil?

        bad!(name, rule) unless shape.match?(text)
        text.to_i
      end

      # Text as a quoted JSON string, of 1 to `max` characters with no control character (R2, R7, R9).
      def text_field(name, rule, max, text)
        bad!(name, rule) unless text.length.between?(1, max)
        bad!(name, "R2") if CONTROL.match?(text)

        quote(text)
      end

      # The `cpf` or `cnpj` member of the payer, without the mask (R6). The document is checked before the name is read.
      def payer_document(id)
        return %("cpf":"#{Cpf.parse(id)}") if Cpf.valid?(id)
        return %("cnpj":"#{Cnpj.parse(id)}") if Cnpj.valid?(id)

        bad!("payerTaxId", "R6")
      end

      # The `devedor` object, after a comma (R7).
      def payer(document, name)
        %(,"devedor":{#{document},"nome":#{text_field("payerName", "R7", 200, name)}})
      end

      # The `devedor` object of an immediate charge, which may have no payer. Both or neither (R7).
      def optional_payer
        id = optional("payerTaxId")
        document = payer_document(id) unless id.nil?
        name = optional("payerName")
        return "" if document.nil? && name.nil?
        bad!("payerName", "R7") if document.nil? || name.nil?

        payer(document, name)
      end

      # The type and the value of a fine, interest, rebate or discount, or nil when both are absent. `types` lists
      # the codes the type may take.
      def pair(name, rule, types)
        type = optional("#{name}Type")
        bad!("#{name}Type", rule) if type && !(type.length == 1 && types.include?(type))
        value = optional("#{name}Value")
        return nil if type.nil? && value.nil?
        bad!("#{name}Value", rule) if type.nil? || value.nil?

        {type:, value: positive("#{name}Value", rule, value)}
      end

      # The closing fields: `solicitacaoPagador` when there is a message (R9), then `chave` and the end of the object.
      def closing(receiver)
        text = optional("message")
        message = text.nil? ? "" : %(,"solicitacaoPagador":#{text_field("message", "R9", 140, text)})
        %(,"chave":#{receiver}#{message}})
      end

      private

      # Text as a JSON string: only `"` and `\` take a backslash before them (pixCharge.R3).
      def quote(text)
        '"' + text.gsub(/["\\]/) { |c| "\\#{c}" } + '"'
      end

      # An amount above zero in hundredths (pixCharge.R5), or nil.
      def cents(text)
        match = MONEY.match(text)
        return nil if match.nil?

        value = (match[1] + match[2].to_s.ljust(2, "0")).to_i
        value unless value.zero?
      end
    end

    module_function

    # Return whether `value` is a txid of 26 to 35 letters and digits, with the ends trimmed (pixCharge.R1). Never
    # raises because of the value.
    def valid_txid?(value)
      TXID.match?(Normalise.bounded(value).to_s)
    end

    # Return the JSON body of an immediate charge, for `PUT /cob/{txid}` or `POST /cob` of the Pix API (pixCharge.R3).
    # It sends nothing. Raises invalid_argument for the first field that is wrong, or for one the record does not have.
    def build_immediate(fields)
      read = Reader.new("pixCharge.buildImmediate", ImmediateChargeInput, fields)
      receiver = read.receiver
      amount = read.positive("amount", "R5", read.required("amount"))
      payer = read.optional_payer
      seconds = read.whole("expiration", "R8", SECONDS, STANDARD_EXPIRATION)
      read.bad!("expiration", "R8") unless seconds.between?(1, MAX_SECONDS)

      %({"calendario":{"expiracao":#{seconds}}#{payer},"valor":{"original":#{money(amount)}}#{read.closing(receiver)})
    end

    # Return the JSON body of a charge with a due date, for `PUT /cobv/{txid}` of the Pix API (pixCharge.R3). It sends
    # nothing and has no clock: the PSP refuses a due date in the past. The errors are those of {build_immediate}.
    def build_due(fields)
      read = Reader.new("pixCharge.buildDue", DueChargeInput, fields)
      receiver = read.receiver
      amount = read.positive("amount", "R5", read.required("amount"))
      due_date = read.required("dueDate")
      due = IsoDate.parse_day(due_date)
      read.bad!("dueDate", "R10") if due.nil?
      payer = read.payer(read.payer_document(read.required("payerTaxId")), read.required("payerName"))
      days = read.whole("validityDays", "R11", DAYS, STANDARD_VALIDITY)
      fine = read.pair("fine", "R12", "12")
      interest = read.pair("interest", "R13", "12345678")
      rebate = read.pair("rebate", "R14", "12")
      read.bad!("rebateValue", "R14") if rebate && rebate[:value] >= ((rebate[:type] == "1") ? amount : HUNDRED)
      discount = read.pair("discount", "R15", "123456")
      if discount && discount[:value] >= ("134".include?(discount[:type]) ? amount : HUNDRED)
        read.bad!("discountValue", "R15")
      end
      discount_date = read.optional("discountDate")
      fixed = discount && "12".include?(discount[:type])
      last = IsoDate.parse_day(discount_date)
      bad_date = fixed ? (last.nil? || last > due) : !discount_date.nil?
      read.bad!("discountDate", "R15") if bad_date

      values = [%("original":#{money(amount)})]
      {"multa" => fine, "juros" => interest, "abatimento" => rebate}.each do |name, pair|
        values << %("#{name}":{"modalidade":#{pair[:type]},"valorPerc":#{money(pair[:value])}}) if pair
      end
      if discount
        value = %("valorPerc":#{money(discount[:value])})
        how = fixed ? %("descontoDataFixa":[{"data":"#{discount_date}",#{value}}]) : value
        values << %("desconto":{"modalidade":#{discount[:type]},#{how}})
      end
      start = %({"calendario":{"dataDeVencimento":"#{due_date}","validadeAposVencimento":#{days}}#{payer})

      %(#{start},"valor":{#{values.join(",")}}#{read.closing(receiver)})
    end

    # Return the last day a charge with a due date can be paid (pixCharge.R16). A due date that is not a business day
    # moves to the next one, `validity_days` calendar days are counted from it, and the last day moves the same way.
    # `closed_days` lists the holidays of the payer's city, which the library does not know. Pass [] for none.
    # Raises invalid_input for a bad due date, invalid_argument for bad validity_days, closed_days or uf, unsupported
    # for a UF whose holidays are on hold, and out_of_range past 9999-12-31.
    def get_last_payment_date(due_date, validity_days, closed_days, uf: nil)
      fn = "pixCharge.getLastPaymentDate"
      business = Calendar.business_days(Calendar.rows_for(fn, uf, "pixCharge.R17"))
      unless validity_days.is_a?(Integer) && validity_days >= 0
        raise Error.bad_argument(fn, "validityDays", "pixCharge.R18", "validityDays must be 0 or more")
      end

      closed = closed_days.is_a?(Array) ? closed_days.map { |day| IsoDate.parse_day(day) } : [nil]
      raise Error.bad_argument(fn, "closedDays", "pixCharge.R17", "closedDays must be a list of dates") if closed.include?(nil)

      due = IsoDate.parse_day(due_date)
      raise Error.new(:invalid_input, fn, "pixCharge.R18", "#{fn}: the due date is not a real day") if due.nil?

      closed = Set.new(closed)
      open = lambda do |from|
        day = from
        day += 1 while IsoDate.in_range?(day) && (!business.call(day) || closed.include?(day))
        day
      end
      last = open.call(open.call(due) + validity_days)
      raise Error.new(:out_of_range, fn, "pixCharge.R19", "#{fn}: the last day is after 9999-12-31") unless IsoDate.in_range?(last)

      IsoDate.iso_date(last)
    end

    # Hundredths with two places, in quotes.
    def money(value)
      whole, places = value.divmod(100)
      format('"%d.%02d"', whole, places)
    end

    private_class_method :money
    private_constant :TXID, :MONEY, :SECONDS, :MAX_SECONDS, :STANDARD_EXPIRATION, :DAYS, :STANDARD_VALIDITY, :CONTROL,
      :HUNDRED, :Reader
  end
end
