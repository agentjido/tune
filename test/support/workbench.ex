defmodule Tune.TestSupport.Workbench do
  @moduledoc false

  import ExUnit.Assertions

  def finished(id) do
    for pid <- Task.Supervisor.children(Tune.UI.TaskSupervisor) do
      ref = Process.monitor(pid)
      assert_receive {:DOWN, ^ref, :process, ^pid, _reason}, 5_000
    end

    Tune.UI.Store.get_run(id)
  end
end
