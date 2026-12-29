defmodule PointsBank.ObanTest do
  use PointsBank.DataCase, async: true

  test "the jobs table exists and accepts durable jobs" do
    job = Oban.insert!(Oban.Job.new(%{}, worker: "PointsBank.ExampleWorker", queue: :default))

    assert Repo.get!(Oban.Job, job.id).state == "available"
  end
end
