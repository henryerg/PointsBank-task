Mox.defmock(PointsBank.Reporting.MockNotifier, for: PointsBank.Reporting.Notifier)

ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(PointsBank.Repo, :manual)
