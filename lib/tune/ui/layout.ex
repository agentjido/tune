if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.Layout do
    @moduledoc false
    use Phoenix.Component

    @doc "Renders the root HTML document for the workbench."
    @spec render(String.t(), map()) :: Phoenix.LiveView.Rendered.t()
    def render("root.html", assigns) do
      ~H"""
      <!DOCTYPE html>
      <html lang="en" data-theme="dark" class="bg-[#12151b] text-gray-100">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <title>Tune · Workbench</title>
          <link rel="icon" href="data:," />
          <link rel="stylesheet" href="/tune.css" />
          <script src="/assets/phoenix/phoenix.js" defer></script>
          <script src="/assets/phoenix_live_view/phoenix_live_view.js" defer></script>
        </head>
        <body>
          {@inner_content}
          <script>
            window.addEventListener("DOMContentLoaded", () => {
              const followCase = function() {
                const list = this.el.querySelector("#cases")
                const current = list.querySelector("[aria-current=true]")
                if (!current) return
                const bounds = list.getBoundingClientRect()
                const item = current.getBoundingClientRect()
                if (item.top < bounds.top) list.scrollTop += item.top - bounds.top
                if (item.bottom > bounds.bottom) list.scrollTop += item.bottom - bounds.bottom
                const detail = this.el.querySelector("#case-details")
                if (detail && this.lastCase !== detail.dataset.selection) {
                  detail.scrollTop = 0
                  if (this.lastCase && detail.getBoundingClientRect().top < 0) {
                    detail.scrollIntoView({block: "start"})
                  }
                }
                this.lastCase = detail?.dataset.selection
              }
              const live = new window.LiveView.LiveSocket("/live", window.Phoenix.Socket, {
                hooks: { Inspector: {mounted: followCase, updated: followCase} }
              })
              live.connect()
              document.addEventListener("keydown", (event) => {
                if (event.ctrlKey || event.metaKey || event.altKey || event.shiftKey || event.defaultPrevented) return
                if (event.target.closest("input,textarea,select,[contenteditable]")) return
                const target = {"/":"case-query", ArrowLeft:"previous-case", ArrowRight:"next-case"}[event.key]
                const control = target && document.getElementById(target)
                if (!control || control.disabled) return
                event.preventDefault()
                if (event.key === "/") control.focus()
                else control.click()
              })
            })
          </script>
        </body>
      </html>
      """
    end
  end

  defmodule Tune.UI.AssetController do
    @moduledoc false
    use Phoenix.Controller, formats: [:html]

    @doc "Serves the packaged workbench stylesheet."
    @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
    def show(conn, _params) do
      conn
      |> put_resp_content_type("text/css")
      |> send_file(200, Application.app_dir(:tune, "priv/tune.css"))
    end
  end
end
