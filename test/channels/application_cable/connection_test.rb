require "test_helper"

# WebSocket connection authentication (docs/BEHAVIOUR_INVENTORY.md, BC-001..BC-015), on
# thecore_auth_commons' real User (#35): a locked user is refused by its active_for_authentication?.
class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  include CableConnectionTestHelpers

  test "BC-001 the host's ApplicationCable::Connection identifies current_user with this concern" do
    assert ApplicationCable::Connection.include?(CableConnectionConcern)
    assert_includes ApplicationCable::Connection.identifiers, :current_user

    connect params: { token: jwt_for(@user.id) }
    assert_equal @user, connection.current_user

    assert_reject_connection { connect params: { token: "nonsense" } }
  end

  test "BC-002 an unlocked Warden session user is the current user and no token is looked at" do
    other = create_user
    connect params: { token: jwt_for(other.id) }, env: { "warden" => warden_returning(@user) }
    assert_equal @user, connection.current_user

    connect env: { "warden" => warden_returning(@user) }
    assert_equal @user, connection.current_user
  end

  test "BC-003 a locked Warden session user is refused, even with a valid JWT of an unlocked user" do
    other = create_user
    @user.update!(locked: true)

    assert_reject_connection do
      connect params: { token: jwt_for(other.id) }, env: { "warden" => warden_returning(@user) }
    end
  end

  test "BC-004 Devise's refusal of the session user falls through to the tokens" do
    refusing = Object.new
    def refusing.user = throw(:warden, scope: :user, message: :locked)

    assert_reject_connection { connect env: { "warden" => refusing } }

    connect params: { token: jwt_for(@user.id) }, env: { "warden" => refusing }
    assert_equal @user, connection.current_user
  end

  test "BC-005 a session object that is not a User is ignored and the JWT decides" do
    connect params: { token: jwt_for(@user.id) }, env: { "warden" => warden_returning(Object.new) }
    assert_equal @user, connection.current_user
  end

  test "BC-006 the token is read from the query, else from the second word of the Authorization header" do
    token = jwt_for(@user.id)

    connect params: { token: token }
    assert_equal @user, connection.current_user

    connect headers: { "Authorization" => "Bearer #{token}" }
    assert_equal @user, connection.current_user

    connect headers: { "Authorization" => "Token #{token}" }
    assert_equal @user, connection.current_user

    connect headers: { "Authorization" => "Bearer #{token} extra" }
    assert_equal @user, connection.current_user

    assert_reject_connection { connect headers: { "Authorization" => token } }

    connect params: { token: "" }, headers: { "Authorization" => "Bearer #{token}" }
    assert_equal @user, connection.current_user

    assert_reject_connection { connect params: { token: "bad" }, headers: { "Authorization" => "Bearer #{token}" } }
  end

  test "BC-007 no session user and no token: rejected" do
    assert_reject_connection { connect }
  end

  test "BC-008 an m2m token connects as its user, and is rejected once the user is locked" do
    with_m2m_token_column do
      @user.update!(encrypted_access_token: BCrypt::Password.create("m2m-secret"))

      connect params: { token: "m2m-secret" }
      assert_equal @user, connection.current_user

      @user.update!(locked: true)
      assert_reject_connection { connect params: { token: "m2m-secret" } }
    end
  end

  test "BC-009 a corrupt m2m digest skips only that user" do
    with_m2m_token_column do
      @user.update!(encrypted_access_token: "not-a-bcrypt")
      second = User.find(create_user.id)
      second.update!(encrypted_access_token: BCrypt::Password.create("m2m-secret"))

      connect params: { token: "m2m-secret" }
      assert_equal second, connection.current_user
    end
  end

  test "BC-011 a JWT-shaped token skips the m2m scan and goes to the JWT decoder" do
    with_m2m_token_column do
      @user.update!(encrypted_access_token: BCrypt::Password.create("aaa.bbb.ccc"))
      assert_reject_connection { connect params: { token: "aaa.bbb.ccc" } }

      connect params: { token: jwt_for(@user.id) }
      assert_equal @user, connection.current_user
    end
  end

  test "BC-010 without the m2m column only the JWT step runs and the transaction survives" do
    assert_not User.column_names.include?("encrypted_access_token")

    assert_reject_connection { connect params: { token: "m2m-secret" } }
    assert User.exists?(@user.id), "the transaction is not aborted"

    connect params: { token: jwt_for(@user.id) }
    assert_equal @user, connection.current_user
  end
end
