# frozen_string_literal: true

module BrasilInterface
  # Received Pix: the refund request, and the notices a PSP sends to your webhook (pixPayment.R1 to R8). It sends and
  # receives nothing: a notification does not prove the payment, so confirm the sender or ask the PSP.
  module PixPayment
    # The fields `build_refund` takes, all text (pixPayment.R2 to R4). Absent and nil optional fields are nil.
    class RefundInput < Data.define(:amount, :nature, :description)
      def initialize(amount:, nature: nil, description: nil)
        super
      end
    end

    # A received Pix (pixPayment.R6).
    PixPaymentInfo = Data.define(:end_to_end_id, :amount, :paid_at, :txid, :receiver, :message)
    # A refund of a received Pix (pixPayment.R7).
    PixRefundInfo = Data.define(:end_to_end_id, :refund_id, :return_id, :amount, :status, :nature, :requested_at,
      :settled_at, :reason)
    # A charge that changed (pixPayment.R8).
    PixChargeNotice = Data.define(:type, :txid, :status, :amount, :pix_code)

    NATURES = %w[ORIGINAL RETIRADA].freeze

    module_function

    # Return the JSON body that asks for a refund, for `PUT /pix/{e2eid}/devolucao/{id}` of the Pix API (pixPayment.R1).
    # It sends nothing. Raises invalid_argument for the first field that is wrong, or for one the record does not have.
    def build_refund(fields)
      read = PixFields::Reader.new("pixPayment.buildRefund", "R1", RefundInput, fields)
      body = %({"valor":#{PixFields.money(read.positive("amount", "R2", read.required("amount")))})
      nature = read.optional("nature")
      body += %(,"natureza":"#{read.choice("nature", "R3", NATURES, nature)}") unless nature.nil?
      description = read.optional("description")
      body += %(,"descricao":#{read.text_field("description", "R4", 140, description)}) unless description.nil?

      "#{body}}"
    end

    # Return the payments of a notification, in order (pixPayment.R6). Raises invalid_input for a body that is not the
    # JSON of a Pix notification.
    def get_payments(body)
      read = PixBody::Reader.new("pixPayment.getPayments", "R5")
      items = read.list(read.parse(body), "pix", "R6")
      read.bad!("pix", "R6") if items.nil?

      items.map do |pix|
        PixPaymentInfo.new(end_to_end_id: read.text(pix, "endToEndId"), amount: read.amount(pix, "valor"),
          paid_at: read.text(pix, "horario"), txid: read.optional(pix, "txid"), receiver: read.optional(pix, "chave"),
          message: read.optional(pix, "infoPagador"))
      end
    end

    # Return the refunds of every payment of a notification, in order (pixPayment.R7). The errors are those of
    # {get_payments}.
    def get_refunds(body)
      read = PixBody::Reader.new("pixPayment.getRefunds", "R5")
      items = read.list(read.parse(body), "pix", "R7")
      read.bad!("pix", "R7") if items.nil?

      items.flat_map do |pix|
        end_to_end_id = read.text(pix, "endToEndId")
        (read.list(pix, "devolucoes") || []).map do |refund|
          times = read.object(refund["horario"], "horario")
          PixRefundInfo.new(end_to_end_id:, refund_id: read.text(refund, "id"), return_id: read.text(refund, "rtrId"),
            amount: read.amount(refund, "valor"), status: read.text(refund, "status"),
            nature: read.optional(refund, "natureza") || "ORIGINAL", requested_at: read.optional(times, "solicitacao"),
            settled_at: read.optional(times, "liquidacao"), reason: read.optional(refund, "motivo"))
        end
      end
    end

    # Return the charges of a charge notification: the immediate ones, then the ones with a due date (pixPayment.R8).
    # The errors are those of {get_payments}.
    def get_charges(body)
      read = PixBody::Reader.new("pixPayment.getCharges", "R5")
      node = read.parse(body)
      immediate = read.list(node, "cobs", "R8")
      due = read.list(node, "cobsv", "R8")
      read.bad!("cobs", "R8") if immediate.nil? && due.nil?

      (immediate || []).map { |charge| charge_notice(read, "immediate", charge) } +
        (due || []).map { |charge| charge_notice(read, "due", charge) }
    end

    # The notice of one charge of the list `type` (pixPayment.R8).
    def charge_notice(read, type, charge)
      PixChargeNotice.new(type:, txid: read.text(charge, "txid"), status: read.text(charge, "status"),
        amount: read.optional_amount(read.child(charge, "valor"), "original"),
        pix_code: read.optional(charge, "pixCopiaECola"))
    end

    private_class_method :charge_notice
    private_constant :NATURES
  end
end
