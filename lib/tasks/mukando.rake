# C-6 (Legal rulings 3.4): a group-only consent withdrawal asked for by
# email to privacy@. Prints ids only.
#
#   bin/rails mukando:withdraw MEMBER_ID=12
namespace :mukando do
  desc "Withdraw one member's group consent (privacy@ request). MEMBER_ID=..."
  task withdraw: :environment do
    member = Mukando::Member.find(ENV.fetch("MEMBER_ID"))
    group = member.group
    Mukando::Withdraw.call(member: member)
    # Rulings 5.3A: a keeper who withdraws is handled like one who closes her
    # account. With no other member left, the group and its book go (C-7).
    if group.active_members.none?
      group.destroy_book!
      puts({ member_id: member.id, group_id: group.id, group_deleted: true }.to_json)
    else
      puts({ member_id: member.id, group_id: member.group_id, withdrawn_at: member.reload.withdrawn_at&.iso8601,
             pseudonymised: member.pseudonymised? }.to_json)
    end
  end
end
