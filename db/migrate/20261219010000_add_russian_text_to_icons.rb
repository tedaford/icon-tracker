class AddRussianTextToIcons < ActiveRecord::Migration[8.1]
  def change
    # The guardian's Russian text for the icon, shown when the interface is
    # in Russian. Each falls back to the English column when blank.
    change_table :icons, bulk: true do |t|
      t.string :name_ru
      t.text :summary_ru
      t.text :history_ru
      t.string :feast_days_ru
    end
  end
end
