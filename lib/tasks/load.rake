namespace :telesub do
  namespace :load do
    desc "Load a synthetic dataset for performance tests (SIZE=small|medium|large|stress, LOAD_PASSWORD required)"
    task seed: :environment do
      require Rails.root.join("lib/synthetic_load")
      password = ENV["LOAD_PASSWORD"].presence || abort("Set LOAD_PASSWORD (min. #{User::MIN_PASSWORD_LENGTH} chars).")
      SyntheticLoad.run(size: ENV.fetch("SIZE", "small"), password:)
    end

    desc "Check financial consistency after a load test (exits non-zero on any discrepancy)"
    task reconcile: :environment do
      require Rails.root.join("lib/synthetic_load_reconciliation")
      report = SyntheticLoadReconciliation.run
      puts JSON.pretty_generate(report)
      exit(1) unless report[:ok]
    end
  end
end
