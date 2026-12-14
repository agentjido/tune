if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.Router do
    @moduledoc "The optional local workbench router."
    use Phoenix.Router
    import Phoenix.LiveView.Router

    pipeline :browser do
      plug(:accepts, ["html"])
      plug(:fetch_session)
      plug(:protect_from_forgery)
      plug(:put_root_layout, html: {Tune.UI.Layout, :root})
      plug(:put_secure_browser_headers)
    end

    get("/tune.css", Tune.UI.AssetController, :show)

    scope "/" do
      pipe_through(:browser)

      live("/", Tune.UI.DashboardLive)
      live("/studies", Tune.UI.StudyLive.Index)
      live("/studies/new", Tune.UI.StudyLive.New)
      live("/studies/:id", Tune.UI.StudyLive.Show)
      live("/studies/:id/settings", Tune.UI.StudyLive.Settings)
      live("/studies/:id/data", Tune.UI.StudyLive.Data)
      live("/studies/:id/metrics", Tune.UI.StudyLive.Metrics)
      live("/studies/:id/preview", Tune.UI.StudyLive.Preview)
      live("/studies/:id/run", Tune.UI.StudyLive.Run, :run)
      live("/studies/:id/optimize", Tune.UI.StudyLive.Run, :optimize)
      live("/studies/:id/verify", Tune.UI.StudyLive.Run, :verify)
      live("/runs/:id/compare", Tune.UI.RunLive.Compare)
      live("/runs/:id", Tune.UI.RunLive.Show)
      live("/runs", Tune.UI.RunLive.Index)
      live("/datasets", Tune.UI.DatasetLive)
      live("/artifacts", Tune.UI.ArtifactLive.Index)
      live("/settings", Tune.UI.SettingsLive)
      get("/runs/:id/artifact", Tune.UI.ArtifactController, :show)
    end
  end
end
