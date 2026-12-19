class AddLocaleToInvitations < ActiveRecord::Migration[8.1]
  def change
    # The language the invitation email is written in. The link in it carries
    # ?locale= so the invitee lands on the site in the same language.
    add_column :invitations, :locale, :string, null: false, default: "en"
  end
end
