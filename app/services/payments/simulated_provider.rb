module Payments
  # Local stand-in for a payment provider. It never contacts a network
  # service and never receives card, bank or PIX data: the operator picks
  # the outcome explicitly.
  module SimulatedProvider
    OUTCOMES = %w[succeeded failed pending].freeze

    module_function

    def reference = "SIM-#{SecureRandom.hex(8).upcase}"

    def failure_reason = "Recusa simulada (demonstração)"
  end
end
