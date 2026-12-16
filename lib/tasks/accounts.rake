require "io/console"

namespace :telesub do
  desc "Create the first admin account (ADMIN_EMAIL, ADMIN_NAME, ADMIN_PASSWORD or interactive prompt). No default password exists."
  task create_admin: :environment do
    email = ENV["ADMIN_EMAIL"].presence || (print("Admin e-mail: ") || $stdin.gets.to_s.strip)
    name = ENV["ADMIN_NAME"].presence || "Administrador"
    password = ENV["ADMIN_PASSWORD"].presence
    if password.nil?
      abort "ADMIN_PASSWORD not set and no terminal to prompt" unless $stdin.tty?
      print "Password (min #{User::MIN_PASSWORD_LENGTH} chars): "
      password = $stdin.noecho(&:gets).to_s.chomp
      puts
    end

    if User.where("lower(email) = ?", email.downcase).exists?
      abort "An account with this e-mail already exists; nothing changed."
    end

    user = User.create!(name:, email:, password:, role: "admin")
    AuditEvent.record!("user.bootstrap_admin", actor: nil, target: user)
    puts "Admin account created for #{user.email}."
  rescue ActiveRecord::RecordInvalid => e
    abort "Could not create admin: #{e.record.errors.full_messages.to_sentence}"
  end
end
