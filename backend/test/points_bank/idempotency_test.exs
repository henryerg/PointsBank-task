defmodule PointsBank.IdempotencyTest do
  use PointsBank.DataCase, async: true

  alias PointsBank.Idempotency
  alias PointsBank.Idempotency.Request

  @buyer_id "0b6c5f0e-6a53-4b0f-9c3b-3f1f4c1f0001"
  @other_buyer_id "0b6c5f0e-6a53-4b0f-9c3b-3f1f4c1f0002"

  describe "a request" do
    test "needs a key of visible ASCII characters" do
      assert {:ok, _request} = Request.new(@buyer_id, :award, "order-42/1", [])
      assert Request.new(@buyer_id, :award, nil, []) == {:error, :idempotency_key_required}

      for invalid <- ["", " ", "two words", "clé", "line\n", String.duplicate("k", 256), 42] do
        assert Request.new(@buyer_id, :award, invalid, []) == {:error, :invalid_idempotency_key}
      end
    end

    test "has a fingerprint that depends on everything but the key" do
      original = request(key: "a")

      assert Request.fingerprint(request(key: "b")) == Request.fingerprint(original)

      for change <- [
            [buyer_id: @other_buyer_id],
            [operation: :reversal],
            [fields: [points: 101]],
            [fields: [points: "100"]],
            [fields: [points: 100, note: ""]]
          ] do
        refute Request.fingerprint(request(change)) == Request.fingerprint(original)
      end
    end
  end

  describe "claim/1" do
    test "gives a new key an ID and returns that ID to identical requests" do
      assert {:new, id} = claim(request())
      assert claim(request()) == {:replay, id}
    end

    test "reports a different request with the same key" do
      {:new, _id} = claim(request())

      assert claim(request(fields: [points: 101])) == {:error, :idempotency_conflict}
    end

    test "keeps the keys of each buyer and operation apart" do
      assert {:new, _id} = claim(request())
      assert {:new, _id} = claim(request(buyer_id: @other_buyer_id))
      assert {:new, _id} = claim(request(operation: :reversal))
    end

    test "frees the key when the transaction fails" do
      Repo.transact(fn ->
        {:new, _id} = Idempotency.claim(request())
        {:error, :failed}
      end)

      assert {:new, _id} = claim(request(fields: [points: 101]))
    end
  end

  defp claim(request) do
    {:ok, result} = Repo.transact(fn -> {:ok, Idempotency.claim(request)} end)
    result
  end

  defp request(changes \\ []) do
    defaults = [buyer_id: @buyer_id, operation: :award, key: "key-1", fields: [points: 100]]
    values = Keyword.merge(defaults, changes)

    {:ok, request} =
      Request.new(values[:buyer_id], values[:operation], values[:key], values[:fields])

    request
  end
end
