# frozen_string_literal: true

module BrasilInterface
  # Pix Automatico: recurrences, their confirmation and their charges (pixAutomatic.R1 to R16). It sends and receives
  # nothing: the HTTP client and the server are yours. A notification does not prove the payment (pixPayment).
  module PixAutomatic
    # What a recurrence id says (pixAutomatic.R2).
    RecurrenceIdInfo = Data.define(:allows_retry, :ispb, :created_on)

    # The fields `build_recurrence` takes, all text (pixAutomatic.R3 to R8). Absent and nil optional fields are nil.
    class RecurrenceInput < Data.define(:contract, :payer_tax_id, :payer_name, :start_date, :frequency, :retry_policy,
      :end_date, :description, :amount, :minimum_amount, :location, :txid)
      def initialize(contract:, payer_tax_id:, payer_name:, start_date:, frequency:, retry_policy:, end_date: nil,
        description: nil, amount: nil, minimum_amount: nil, location: nil, txid: nil)
        super
      end
    end

    # The fields `build_confirmation` takes, all text (pixAutomatic.R9 to R11). Absent and nil optional fields are nil.
    class ConfirmationInput < Data.define(:recurrence_id, :expires_at, :payer_tax_id, :ispb, :account, :branch)
      def initialize(recurrence_id:, expires_at:, payer_tax_id:, ispb:, account:, branch: nil)
        super
      end
    end

    # The fields `build_charge` takes, all text (pixAutomatic.R4, R6, R7, R9, R11 to R13). Absent and nil optional
    # fields are nil.
    class RecurringChargeInput < Data.define(:recurrence_id, :amount, :due_date, :account, :account_type, :branch,
      :adjust_to_business_day, :message)
      def initialize(recurrence_id:, amount:, due_date:, account:, account_type:, branch: nil,
        adjust_to_business_day: nil, message: nil)
        super
      end
    end

    # A recurrence that changed (pixAutomatic.R14, R15). The reason is the rejection, or else the cancellation.
    RecurrenceNotice = Data.define(:recurrence_id, :status, :reason_code, :reason)
    # A recurring charge that changed (pixAutomatic.R14, R16).
    RecurringChargeNotice = Data.define(:recurrence_id, :status, :reason_code, :reason, :txid, :amount)

    # Reads the fields of a request in the order of its type, and raises at the first wrong one (pixAutomatic.R3).
    class Reader < PixFields::Reader
      def initialize(fn, klass, fields)
        super(fn, "R3", klass, fields)
      end

      # A day that exists, `YYYY-MM-DD` (R6).
      def day(name, text)
        bad!(name, "R6") if IsoDate.parse_day(text).nil?

        text
      end

      # The recurrence id, trimmed, as `"idRec"` (R9).
      def id
        id = Normalise.trim(required("recurrenceId"))
        bad!("recurrenceId", "R9") unless PixAutomatic.valid_recurrence_id?(id)

        %("idRec":"#{id}")
      end

      # The account of the receiver or the payer, as `"conta"` (R11).
      def account
        %("conta":#{text_field("account", "R11", 20, required("account"))})
      end

      # The `valor` object of a recurrence, after a comma, or nothing (R7).
      def value
        fixed = optional("amount")
        amount = fixed.nil? ? nil : positive("amount", "R7", fixed)
        floor = optional("minimumAmount")
        if floor.nil?
          return amount.nil? ? "" : %(,"valor":{"valorRec":#{PixFields.money(amount)}})
        end

        minimum = positive("minimumAmount", "R7", floor)
        bad!("minimumAmount", "R7") unless amount.nil?

        %(,"valor":{"valorMinimoRecebedor":#{PixFields.money(minimum)}})
      end
    end

    ID = /\AR([RN])([0-9A-Z]{8})([0-9]{4})([0-9]{2})([0-9]{2})[0-9A-Za-z]{11}\z/ # R1
    # R10: the day, then the time with a fraction of a second if any, and `Z` or an offset
    TIME = /\A([0-9]{4}-[0-9]{2}-[0-9]{2})T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]+)?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])\z/
    ISPB = /\A[0-9A-Z]{8}\z/ # R11
    LOCATION = /\A[0-9]{1,16}\z/ # R8
    MAX_LOCATION = 9_007_199_254_740_991 # R8: a safe integer
    FREQUENCIES = %w[SEMANAL MENSAL TRIMESTRAL SEMESTRAL ANUAL].freeze # R5
    POLICIES = %w[NAO_PERMITE PERMITE_3R_7D].freeze # R5
    ACCOUNT_TYPES = %w[CORRENTE POUPANCA PAGAMENTO].freeze # R12

    module_function

    # Return whether `value` is a well-formed recurrence id, `idRec` (pixAutomatic.R1), with its ends trimmed. Never
    # raises because of the value.
    def valid_recurrence_id?(value)
      match = ID.match(Normalise.bounded(value).to_s)
      !match.nil? && !IsoDate.parse_day("#{match[3]}-#{match[4]}-#{match[5]}").nil?
    end

    # Return what a recurrence id says: whether it allows a retry, the ISPB and the creation day (pixAutomatic.R2).
    # Raises invalid_input for an id that {valid_recurrence_id?} refuses.
    def get_recurrence_info(value)
      unless valid_recurrence_id?(value)
        raise Error.new(:invalid_input, "pixAutomatic.getRecurrenceInfo", "pixAutomatic.R1",
          "pixAutomatic.getRecurrenceInfo: not a recurrence id")
      end

      id = Normalise.bounded(value).to_s
      RecurrenceIdInfo.new(allows_retry: id[1] == "R", ispb: id[2, 8].to_s,
        created_on: "#{id[10, 4]}-#{id[14, 2]}-#{id[16, 2]}")
    end

    # Return the JSON body that creates a recurrence, for `POST /rec` of the Pix API (pixAutomatic.R3). It sends
    # nothing. Raises invalid_argument for the first field that is wrong, or for one the record does not have.
    def build_recurrence(fields)
      read = Reader.new("pixAutomatic.buildRecurrence", RecurrenceInput, fields)
      contract = read.text_field("contract", "R4", 35, read.required("contract"))
      document = read.document(read.required("payerTaxId"), "R4")
      name = read.text_field("payerName", "R4", 140, read.required("payerName"))
      start = read.day("startDate", read.required("startDate"))
      frequency = read.choice("frequency", "R5", FREQUENCIES, read.required("frequency"))
      policy = read.choice("retryPolicy", "R5", POLICIES, read.required("retryPolicy"))
      last = read.optional("endDate")
      final = ""
      unless last.nil?
        read.bad!("endDate", "R6") if read.day("endDate", last) < start
        final = %("dataFinal":"#{last}",)
      end
      about = read.optional("description")
      object = about.nil? ? "" : %(,"objeto":#{read.text_field("description", "R4", 35, about)})
      value = read.value
      location = read.optional("location")
      loc = ""
      unless location.nil?
        read.bad!("location", "R8") unless LOCATION.match?(location) && location.to_i <= MAX_LOCATION
        loc = %(,"loc":#{location.to_i})
      end
      txid = read.optional("txid")
      journey = ""
      unless txid.nil?
        read.bad!("txid", "R8") unless PixCharge.valid_txid?(txid) && Normalise.trim(txid) == txid
        journey = %(,"ativacao":{"dadosJornada":{"txid":"#{txid}"}})
      end
      link = %("vinculo":{"contrato":#{contract},"devedor":{#{document},"nome":#{name}}#{object}})
      calendar = %("calendario":{"dataInicial":"#{start}",#{final}"periodicidade":"#{frequency}"})

      %({#{link},#{calendar}#{value},"politicaRetentativa":"#{policy}"#{loc}#{journey}})
    end

    # Return the JSON body that asks the payer to confirm a recurrence, for `POST /solicrec` of the Pix API
    # (pixAutomatic.R3). It sends nothing. The errors are those of {build_recurrence}.
    def build_confirmation(fields)
      read = Reader.new("pixAutomatic.buildConfirmation", ConfirmationInput, fields)
      id = read.id
      expires_at = read.required("expiresAt")
      match = TIME.match(expires_at)
      read.bad!("expiresAt", "R10") if match.nil? || IsoDate.parse_day(match[1]).nil?
      document = read.document(read.required("payerTaxId"), "R11")
      ispb = read.required("ispb")
      read.bad!("ispb", "R11") unless ISPB.match?(ispb)
      account = read.account
      payer = %(#{read.member("agencia", "branch", "R11", 4)}#{account},#{document})
      calendar = %("calendario":{"dataExpiracaoSolicitacao":"#{expires_at}"})

      %({#{id},#{calendar},"destinatario":{#{payer},"ispbParticipante":"#{ispb}"}})
    end

    # Return the JSON body of a charge of a recurrence, for `PUT /cobr/{txid}` or `POST /cobr` of the Pix API
    # (pixAutomatic.R3). It sends nothing. The errors are those of {build_recurrence}.
    def build_charge(fields)
      read = Reader.new("pixAutomatic.buildCharge", RecurringChargeInput, fields)
      id = read.id
      amount = PixFields.money(read.positive("amount", "R7", read.required("amount")))
      due_date = read.day("dueDate", read.required("dueDate"))
      account = read.account
      type = read.choice("accountType", "R12", ACCOUNT_TYPES, read.required("accountType"))
      branch = read.member("agencia", "branch", "R11", 4)
      flag = read.optional("adjustToBusinessDay") || "true"
      adjust = read.choice("adjustToBusinessDay", "R13", %w[true false], flag)
      start = %({#{id},#{read.member("infoAdicional", "message", "R4", 140)})
      middle = %("calendario":{"dataDeVencimento":"#{due_date}"},"valor":{"original":#{amount}})
      receiver = %("recebedor":{#{branch}#{account},"tipoConta":"#{type}"})

      %(#{start}#{middle},"ajusteDiaUtil":#{adjust},#{receiver}})
    end

    # Return the recurrences of a notification, in order (pixAutomatic.R15). Raises invalid_input for a body that is not
    # the JSON of a recurrence notification.
    def get_recurrences(body)
      read = PixBody::Reader.new("pixAutomatic.getRecurrences", "R14")
      items = read.list(read.parse(body), "recs", "R15")
      read.bad!("recs", "R15") if items.nil?

      items.map { |item| recurrence_notice(read, item) }
    end

    # Return the recurring charges of a notification, in order (pixAutomatic.R16). The errors are those of
    # {get_recurrences}.
    def get_charges(body)
      read = PixBody::Reader.new("pixAutomatic.getCharges", "R14")
      items = read.list(read.parse(body), "cobsr", "R16")
      read.bad!("cobsr", "R16") if items.nil?

      items.map do |item|
        notice = recurrence_notice(read, item)
        RecurringChargeNotice.new(recurrence_id: notice.recurrence_id, status: notice.status,
          reason_code: notice.reason_code, reason: notice.reason, txid: read.text(item, "txid"),
          amount: read.optional_amount(read.child(item, "valor"), "original"))
      end
    end

    # The recurrence notice of a node, which both notices have. The reason is `encerramento.rejeicao` when that is there
    # and not empty, else `encerramento.cancelamento` (pixAutomatic.R14).
    def recurrence_notice(read, node)
      ending = read.child(node, "encerramento")
      rejection = read.child(ending, "rejeicao")
      why = rejection.empty? ? read.child(ending, "cancelamento") : rejection
      RecurrenceNotice.new(recurrence_id: read.text(node, "idRec"), status: read.text(node, "status"),
        reason_code: read.optional(why, "codigo"), reason: read.optional(why, "descricao"))
    end

    private_class_method :recurrence_notice
    private_constant :ID, :TIME, :ISPB, :LOCATION, :MAX_LOCATION, :FREQUENCIES, :POLICIES, :ACCOUNT_TYPES, :Reader
  end
end
