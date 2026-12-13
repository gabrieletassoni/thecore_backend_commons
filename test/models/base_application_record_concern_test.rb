# frozen_string_literal: true

require 'test_helper'

# Rich content and assets on every model (BC-065..BC-067), on PushSubscriber with Action Text and
# Active Storage loaded for real in the Dummy app (#41).
class BaseApplicationRecordConcernTest < ActiveSupport::TestCase
  setup do
    @user = create_user
    @record = PushSubscriber.subscribe_for(@user, endpoint: 'https://example.com/push/assets')
    @other = PushSubscriber.subscribe_for(@user, endpoint: 'https://example.com/push/other')
  end

  def text_file(name = 'a.txt', body = 'hello')
    { io: StringIO.new(body), filename: name, content_type: 'text/plain' }
  end

  test 'BC-065 rich_content is Action Text, rendered by rich_content_html; nil without rich content' do
    assert PushSubscriber.reflect_on_association(:rich_text_rich_content)
    assert_nil @record.send(:rich_content_html)

    @record.update!(rich_content: '<p>Hello <strong>world</strong></p>')

    html = PushSubscriber.find(@record.id).send(:rich_content_html)
    assert_includes html, '<strong>world</strong>'
    assert_includes html, 'Hello'
  end

  test 'BC-066 assets_paths lists each attachment with its id, filename, content type and blob URL' do
    @record.assets.attach(text_file)
    attachment = @record.assets.attachments.sole

    assert_equal [{ id: attachment.id, filename: 'a.txt', content_type: 'text/plain',
                    url: "/blobs/redirect/#{attachment.blob.signed_id}/a.txt" }],
                 @record.send(:assets_paths)
  end

  test 'BC-067 append_assets attaches files after the commit, any content type' do
    @record.update!(append_assets: [text_file('a.txt'),
                                    text_file('b.bin').merge(content_type: 'application/octet-stream')])

    assert_equal %w[a.txt b.bin], @record.reload.assets.map { |a| a.filename.to_s }.sort
    assert_nil @record.append_assets
  end

  test "BC-067 remove_assets purges this record's attachments by id, ignoring another record's" do
    @record.assets.attach([text_file('a.txt'), text_file('b.txt')])
    @other.assets.attach(text_file('c.txt'))
    a, b = @record.assets.attachments.order(:id).to_a
    foreign = @other.assets.attachments.sole

    @record.update!(remove_assets: [a.id.to_s, foreign.id])
    assert_equal [b.id], @record.reload.assets.attachments.pluck(:id)
    assert @other.reload.assets.attached?

    @record.update!(remove_assets: b.id)
    assert_not @record.reload.assets.attached?
    assert_nil @record.remove_assets
  end
end
