# Production-safe seeds: only the settings singleton. Fictitious demo data is
# a separate, explicit task: bin/rails telesub:demo_seed (see README).
AppSetting.instance
