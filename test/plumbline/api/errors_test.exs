# Splode generates exception/1 with a struct in its return spec. The contract
# must repeat that spec exactly.
# credo:disable-for-this-file Credo.Check.Warning.SpecWithStruct
defmodule Tune.PublicAPI.ErrorsTest do
  use Plumbline.APICase, async: true

  public_api Tune.Error do
    @function splode_error?: 2
    @function traverse_errors: 2
    @function unwrap!: 1
    @function unwrap!: 2
    @type class() :: %{
            :__struct__ => class_module(),
            :__exception__ => true,
            :errors => [t()],
            :class => error_class(),
            :bread_crumbs => [String.t()],
            :vars => Keyword.t(),
            :stacktrace => Splode.Stacktrace.t() | nil,
            :context => map(),
            optional(atom()) => any()
          }
    @type class_module() ::
            Tune.Error.Execution | Tune.Error.Invalid | Tune.Error.Output | Tune.Error.Unknown
    @type error_class() :: :execution | :invalid | :output | :unknown
    @type t() :: %{
            :__struct__ => module(),
            :__exception__ => true,
            :class => error_class(),
            :bread_crumbs => [String.t()],
            :vars => Keyword.t(),
            :stacktrace => Splode.Stacktrace.t() | nil,
            :context => map(),
            optional(atom()) => any()
          }
  end

  public_api Tune.Error.Execution do
    @function exception: 0
    @function message: 1
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Execution{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            errors: term(),
            path: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            errors: :optional,
            path: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Execution.Callback do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Execution.Callback{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            message: term(),
            path: term(),
            splode: term(),
            stacktrace: term(),
            value: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            message: :optional,
            path: :optional,
            splode: :optional,
            stacktrace: :optional,
            value: :optional,
            vars: :optional
  end

  public_api Tune.Error.Execution.Failed do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Execution.Failed{
            __exception__: term(),
            bread_crumbs: term(),
            cause: term(),
            class: term(),
            path: term(),
            result: term(),
            splode: term(),
            stacktrace: term(),
            step: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            cause: :optional,
            class: :optional,
            path: :optional,
            result: :optional,
            splode: :optional,
            stacktrace: :optional,
            step: :optional,
            vars: :optional
  end

  public_api Tune.Error.Execution.LimitReached do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Execution.LimitReached{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            limit: term(),
            message: term(),
            path: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            limit: :optional,
            message: :optional,
            path: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Invalid do
    @function exception: 0
    @function message: 1
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Invalid{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            errors: term(),
            path: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            errors: :optional,
            path: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Invalid.Dataset do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Invalid.Dataset{
            __exception__: term(),
            bread_crumbs: term(),
            cause: term(),
            class: term(),
            path: term(),
            split: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            cause: :optional,
            class: :optional,
            path: :optional,
            split: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Invalid.Definition do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Invalid.Definition{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            details: term(),
            message: term(),
            path: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            details: :optional,
            message: :optional,
            path: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Invalid.Input do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Invalid.Input{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            errors: term(),
            message: term(),
            path: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            errors: :optional,
            message: :optional,
            path: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Invalid.Option do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Invalid.Option{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            message: term(),
            option: term(),
            path: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            message: :optional,
            option: :optional,
            path: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Optimization.Failed do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Optimization.Failed{
            __exception__: term(),
            bread_crumbs: term(),
            cause: term(),
            class: term(),
            message: term(),
            path: term(),
            report: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            cause: :optional,
            class: :optional,
            message: :optional,
            path: :optional,
            report: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Output do
    @function exception: 0
    @function message: 1
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Output{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            errors: term(),
            path: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            errors: :optional,
            path: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Output.Invalid do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Output.Invalid{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            errors: term(),
            message: term(),
            path: term(),
            response: term(),
            splode: term(),
            stacktrace: term(),
            value: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            errors: :optional,
            message: :optional,
            path: :optional,
            response: :optional,
            splode: :optional,
            stacktrace: :optional,
            value: :optional,
            vars: :optional
  end

  public_api Tune.Error.Output.Parse do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Output.Parse{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            field: term(),
            message: term(),
            path: term(),
            reply: term(),
            response: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            field: :optional,
            message: :optional,
            path: :optional,
            reply: :optional,
            response: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Output.Rejected do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Output.Rejected{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            message: term(),
            path: term(),
            reason: term(),
            response: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            message: :optional,
            path: :optional,
            reason: :optional,
            response: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Unknown do
    @function exception: 0
    @function message: 1
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Unknown{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            errors: term(),
            path: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            errors: :optional,
            path: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end

  public_api Tune.Error.Unknown.Unknown do
    @function exception: 0
    @spec exception(opts :: Keyword.t()) :: %Tune.Error.Unknown.Unknown{
            __exception__: term(),
            bread_crumbs: term(),
            class: term(),
            error: term(),
            path: term(),
            splode: term(),
            stacktrace: term(),
            vars: term()
          }
    @struct __exception__: :optional,
            bread_crumbs: :optional,
            class: :optional,
            error: :optional,
            path: :optional,
            splode: :optional,
            stacktrace: :optional,
            vars: :optional
  end
end
