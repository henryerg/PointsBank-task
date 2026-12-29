defmodule PointsBank.MembershipTest do
  use PointsBank.DataCase, async: true

  alias PointsBank.{Ledger, Membership}

  test "enrolling a member opens an empty points account" do
    assert {:ok, member} = Membership.enroll_member("AB123456")
    assert Ledger.points_balance(member.id) == {:ok, 0}
  end

  test "a member is found by number, whatever its case and surrounding spaces" do
    {:ok, member} = Membership.enroll_member(" ab123456 ")

    assert member.membership_number == "AB123456"
    assert Membership.resolve("AB123456") == {:ok, member}
    assert Membership.resolve("ab123456 ") == {:ok, member}
  end

  test "a membership number belongs to one member" do
    {:ok, member} = Membership.enroll_member("AB123456")

    assert Membership.enroll_member("ab123456") == {:error, :membership_number_taken}
    assert Membership.resolve("AB123456") == {:ok, member}
  end

  test "malformed numbers cannot be enrolled and are never found" do
    for invalid <- ["", "AB12", String.duplicate("A", 21), "AB-123456", "ÄB123456", 123_456, nil] do
      assert Membership.enroll_member(invalid) == {:error, :invalid_membership_number}
      assert Membership.resolve(invalid) == {:error, :member_not_found}
    end
  end

  test "an unknown number is not found" do
    assert Membership.resolve("ZZ999999") == {:error, :member_not_found}
  end
end
