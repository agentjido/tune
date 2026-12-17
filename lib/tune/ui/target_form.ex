if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.TargetForm do
    @moduledoc false
    use Phoenix.Component

    alias Tune.UI.Recipes.StructuredPrompt

    @fields ~w(instructions input_name output_name output_type model teacher_model proposal_model adapter strategy revision)
    @json_fields ~w(strategy_options limits threshold choices)

    @doc "Converts the study configuration to editable form values."
    @spec params(map(), String.t(), String.t()) :: map()
    def params(config, name, recipe) do
      config
      |> Map.take(@fields ++ @json_fields)
      |> Map.new(fn {k, v} ->
        {k, if(k in @json_fields, do: Tune.JSON.pretty_encode!(v), else: v)}
      end)
      |> Map.merge(%{"name" => name, "recipe" => recipe})
    end

    @doc "Applies a form change and resets options when the strategy changes."
    @spec change(map()) :: map()
    def change(%{"_target" => ["study", "strategy"], "study" => params}) do
      options =
        if params["strategy"] == "labeled_few_shot",
          do: StructuredPrompt.default_config()["strategy_options"],
          else: %{}

      Map.put(params, "strategy_options", Tune.JSON.pretty_encode!(options))
    end

    def change(%{"study" => params}), do: params

    @doc "Decodes JSON fields and merges submitted values into the configuration."
    @spec config(map(), map()) :: {:ok, map()} | {:error, Exception.t()}
    def config(base, params) do
      config = Map.merge(base, Map.take(params, @fields))

      params
      |> Map.take(@json_fields)
      |> Enum.reduce_while({:ok, config}, fn {field, text}, {:ok, acc} ->
        case JSON.decode(text) do
          {:ok, value} ->
            {:cont, {:ok, Map.put(acc, field, value)}}

          {:error, _} ->
            {:halt,
             Tune.Input.invalid("Enter valid JSON for #{String.replace(field, "_", " ")}.")}
        end
      end)
    end

    attr(:form, :any, required: true)
    attr(:models, :list, required: true)
    attr(:recipe, :string, required: true)
    attr(:error, :any, default: nil)

    @spec fields(map()) :: Phoenix.LiveView.Rendered.t()
    def fields(assigns) do
      ~H"""
      <div class="space-y-5">
        <label class="block text-sm font-medium">Study name
          <input class="input mt-1.5 w-full" name="study[name]" value={@form[:name].value} required maxlength="180"/>
        </label>
        <div :if={@recipe == "structured_prompt"} class="space-y-5">
          <label class="block text-sm font-medium">Instructions
            <textarea class="textarea mt-1.5 min-h-28 w-full font-mono" name="study[instructions]">{@form[:instructions].value}</textarea>
          </label>
          <div class="grid gap-4 md:grid-cols-3">
            <label class="block text-sm font-medium">Input field
              <input class="input mt-1.5 w-full" name="study[input_name]" value={@form[:input_name].value} required />
            </label>
            <label class="block text-sm font-medium">Output field
              <input class="input mt-1.5 w-full" name="study[output_name]" value={@form[:output_name].value} required />
            </label>
            <label class="block text-sm font-medium">Output type
              <select class="select mt-1.5 w-full" name="study[output_type]">
                <option :for={type <- ~w(string integer float boolean)} value={type} selected={@form[:output_type].value == type}>{type}</option>
              </select>
            </label>
          </div>
        </div>
        <div :if={@recipe == "routing"} class="grid gap-5 sm:grid-cols-2">
          <label class="block text-sm font-medium">Review threshold
            <input class="input mt-1.5 w-full" name="study[threshold]" type="number" min="0" max="100" value={@form[:threshold].value} required/>
            <span class="mt-1 block font-normal text-gray-400">Send a ticket for review at or above this risk.</span>
          </label>
          <label class="block text-sm font-medium">Search choices (JSON)
            <textarea class="textarea mt-1.5 w-full font-mono" name="study[choices]" rows="4" required>{@form[:choices].value}</textarea>
            <span class="mt-1 block font-normal text-gray-400">Use whole numbers from 0 to 100.</span>
          </label>
        </div>
        <label :if={@recipe == "agent_traces"} class="block text-sm font-medium">Revision name
          <input class="input mt-1.5 w-full" name="study[revision]" value={@form[:revision].value} required />
          <span class="mt-1 block font-normal text-gray-400">Identify this version when you compare runs. Add redacted traces on the Cases tab.</span>
        </label>
        <div :if={@recipe in ["structured_prompt", "saved_responses"]} class="space-y-5">
          <label class="block text-sm font-medium">{if @recipe == "structured_prompt", do: "Target model", else: "Judge model"}
            <input class="input mt-1.5 w-full font-mono" list="tune-models" name="study[model]" value={@form[:model].value} required />
          </label>
          <datalist id="tune-models"><option :for={model <- @models} value={model}></option></datalist>
          <div :if={@recipe == "structured_prompt"} class="grid gap-5 sm:grid-cols-2">
            <label class="block text-sm font-medium">Adapter
              <select class="select mt-1.5 w-full" name="study[adapter]">
                <option :for={adapter <- ~w(chat json xml)} value={adapter} selected={@form[:adapter].value == adapter}>{adapter}</option>
              </select>
            </label>
            <label class="block text-sm font-medium">Search strategy
              <select class="select mt-1.5 w-full font-mono" name="study[strategy]">
                <option :for={strategy <- StructuredPrompt.strategies()} value={strategy} selected={@form[:strategy].value == strategy}>{strategy}</option>
              </select>
            </label>
          </div>
          <p :if={@recipe == "structured_prompt"} class="text-xs text-gray-400">Changing the strategy resets its options. Use the settings below to adjust them.</p>
          <details class="rounded-lg border border-gray-700 p-4" open={@error != nil}>
            <summary class="cursor-pointer text-sm font-semibold">Limits and search options</summary>
            <div :if={@recipe == "structured_prompt"} class="mt-4 grid gap-4 sm:grid-cols-2">
              <label :for={{role,label} <- [teacher_model: "Teacher model", proposal_model: "Proposal model"]} class="text-sm">{label}
                <input class="input mt-1.5 w-full" list="tune-models" name={@form[role].name} value={@form[role].value} placeholder="Optional" />
              </label>
            </div>
            <div class="mt-4 grid gap-4 sm:grid-cols-2">
              <label :if={@recipe == "structured_prompt"} class="text-sm">Strategy options (JSON)
                <textarea class="textarea mt-1.5 min-h-32 w-full font-mono" name="study[strategy_options]">{@form[:strategy_options].value}</textarea>
              </label>
              <label class="text-sm">Limits (JSON)
                <textarea class="textarea mt-1.5 min-h-32 w-full font-mono" name="study[limits]">{@form[:limits].value}</textarea>
              </label>
            </div>
          </details>
        </div>
      </div>
      """
    end
  end
end
