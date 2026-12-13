defmodule Tune.ArtifactSchemaTest do
  use ExUnit.Case, async: true

  alias Tune.Artifact
  alias Tune.Artifact.Program
  alias Tune.Error.Invalid.Definition
  alias Tune.Predictor

  defp predictor(schema) do
    {:ok, predictor} = Predictor.new(signature: [inputs: [q: schema], outputs: [a: Zoi.string()]])
    predictor
  end

  defp legacy(entry, target) do
    data = %{
      "version" => 1,
      "target_fingerprint" => target,
      "parameters" => %{
        "root" => %{
          "kind" => "predictor",
          "instructions" => "Read.",
          "demos" => [],
          "fingerprint" => entry
        }
      },
      "provenance" => %{"kind" => "program"}
    }

    {:ok, artifact} = Artifact.decode(JSON.encode!(data))
    artifact
  end

  test "a verified v1 program can still load and keep its original encoding" do
    v1 =
      legacy(
        "ddfcac3a8543e86c2fcee51608245e3f8542f72506d98dcb473217852aee7926",
        "beeceb871a9ff689a370f4ce19f4a8ab5f4c371119363d488ad8bc6d3045daf2"
      )

    assert {:ok, loaded} = Tune.load(v1, predictor(Zoi.string()))
    assert loaded.signature.instructions == "Read."
    assert {:ok, json} = Artifact.encode(v1)
    assert JSON.decode!(json)["version"] == 1
    assert {:error, %Definition{}} = Tune.load(v1, predictor(Zoi.integer()))

    assert {:error, %Definition{}} =
             Tune.load(
               put_in(v1.parameters["root"]["fingerprint"], "altered"),
               predictor(Zoi.string())
             )
  end

  test "ambiguous legacy contracts require a trusted re-export" do
    dict =
      legacy(
        "1a1a95e0f41e93109cb39f890c7657340ccfc7068b4326957b912d17404807e2",
        "af9e17b1a9b1478eb29a56b1c0553012e35bc40eda7687b0a77716dda8689ce9"
      )

    number =
      legacy(
        "1319654e4828eebfa5ab9e21286f08a1843c4a0eda5fe70f2682cb0e7ee73fdd",
        "0ee33fa3ecc28282fcb02d33be4b948c685445d99e385530d662521966c13417"
      )

    nested =
      legacy(
        "397d45b39b97e4ba731f74a063d73c6d2384b0b48142d2fe792066be1f669178",
        "b27046e6789fdd4a30d59dc3e03160c9ef5a20130729f378578a130ce7d34586"
      )

    for {artifact, schema} <- [
          {dict, Zoi.map(Zoi.string(), Zoi.integer())},
          {number, Zoi.float()},
          {number, Zoi.number()},
          {nested, Zoi.union([Zoi.string(), Zoi.number()])}
        ] do
      assert {:error, %Definition{message: message}} = Tune.load(artifact, predictor(schema))
      assert message =~ "re-export"
    end
  end

  test "v2 distinguishes nested record and numeric contracts independently of values" do
    record = fn schema -> Zoi.map(Zoi.string(), schema) end

    wrap = fn schema ->
      Zoi.array(Zoi.map(%{"description" => Zoi.union([schema, Zoi.null()])}))
    end

    for {a, b} <- [
          {record.(Zoi.string()), record.(Zoi.integer())},
          {Zoi.float(), Zoi.number()},
          {wrap.(record.(Zoi.float())), wrap.(record.(Zoi.number()))},
          {Zoi.map(Zoi.min(Zoi.string(), 2), Zoi.string()), record.(Zoi.string())}
        ] do
      target = predictor(a)
      assert {:ok, artifact} = Tune.dump(%Tune.Result{value: target})
      assert artifact.version == 2
      assert {:ok, json} = Artifact.encode(artifact)
      assert {:ok, decoded} = Artifact.decode(json)
      assert {:ok, ^target} = Tune.load(decoded, target)
      assert {:error, %Definition{}} = Tune.load(decoded, predictor(b))
    end

    assert Program.fingerprint(predictor(record.(Zoi.string(description: "a")))) ==
             Program.fingerprint(predictor(record.(Zoi.string(description: "b"))))
  end

  test "record key transforms are rejected at every nesting depth" do
    schema = Zoi.map(Zoi.transform(Zoi.string(), &String.trim/1), Zoi.integer())

    for nested <- [schema, Zoi.array(schema), Zoi.map(%{"nested" => schema})] do
      assert {:error, %Definition{message: message}} = Tune.Field.new({:record, nested})
      assert message =~ "transforms"
    end
  end
end
