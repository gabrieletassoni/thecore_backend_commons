require "test_helper"

# ThecoreBackendCommons.smart_merge composes json_attrs across concerns. It lives here (not in
# model_driven_api, which depends on this gem) so that this gem's own TimeZoneAware and
# BaseApplicationRecordConcern — and every sibling gem built on it — can use it without
# depending upward. ModelDrivenApi.smart_merge delegates to it, so the semantics must stay
# identical to the original deep_merge-based implementation.
class SmartMergeTest < ActiveSupport::TestCase
  test "BC-068 extends existing arrays instead of replacing them" do
    src = { methods: [:a], except: [:x] }
    ThecoreBackendCommons.smart_merge(src, { methods: [:b] })
    assert_equal [:a, :b], src[:methods]
    assert_equal [:x], src[:except]
  end

  test "BC-068 deep-merges nested hashes" do
    src = { include: { user: { only: [:id] } } }
    ThecoreBackendCommons.smart_merge(src, { include: { user: { only: [:email] }, site: { only: [:id] } } })
    assert_equal({ user: { only: [:id, :email] }, site: { only: [:id] } }, src[:include])
  end

  test "BC-068 mutates and returns src, like ModelDrivenApi.smart_merge always did" do
    src = { methods: [:a] }
    assert_same src, ThecoreBackendCommons.smart_merge(src, { methods: [:b] })
  end

  test "BC-068 is a no-op when merging an empty hash" do
    assert_equal({ except: [] }, ThecoreBackendCommons.smart_merge({ except: [] }, {}))
  end

  test "BC-068 the entry's cases" do
    merge = ->(src, dest) { ThecoreBackendCommons.smart_merge(src, dest) }

    assert_equal({ methods: %i[a b c] }, merge.call({ methods: %i[a b] }, { methods: %i[b c] }))
    assert_equal({ a: 2 }, merge.call({ a: 1 }, { a: 2 }))
    assert_equal({ a: 1 }, merge.call({ a: 1 }, { a: nil }))
    assert_equal({ except: [], methods: [:x] }, merge.call({ except: [] }, { methods: [:x] }))
    assert_equal({ "methods" => [:a], methods: [:b] }, merge.call({ "methods" => [:a] }, { methods: [:b] }))
    assert_equal({ include: [{ a: 2 }] }, merge.call({ include: [{ a: 1 }] }, { include: [{ a: 2 }] }))
    assert_equal({ only: [:b] }, merge.call({ only: :a }, { only: [:b] }))
  end
end
