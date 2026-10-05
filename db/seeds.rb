# Idempotent. Creates a sample login with a ready-made household so a fresh
# checkout has something on the table:
#
#   email:    demo@kitchentable.test
#   password: password123
#
# Never runs in production.
return if Rails.env.production?

user = User.find_or_create_by!(email_address: "demo@kitchentable.test") do |u|
  u.first_name = "Demo"
  u.password = "password123"
end

if user.households.none?
  household = Households::DemoBuilder.call(user: user)
  household.update!(name: "Demo family", demo: false)
  puts "Seeded #{household.name} (#{household.entries.count} entries). Sign in as #{user.email_address} / password123"
end
