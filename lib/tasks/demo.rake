# Fictitious demonstration data. Idempotent: running it again does not
# duplicate anything. Every name carries "(demo)" and every e-mail uses the
# reserved example.test domain.
namespace :telesub do
  desc "Load fictitious demo data (refuses in production unless ALLOW_DEMO_SEED=1). DEMO_PASSWORD sets demo account passwords."
  task demo_seed: :environment do
    if Rails.env.production? && ENV["ALLOW_DEMO_SEED"] != "1"
      abort "Refusing to load demo data in production. Set ALLOW_DEMO_SEED=1 for a demonstration deployment."
    end

    DemoSeed.run(password: ENV["DEMO_PASSWORD"].presence)
  end
end
