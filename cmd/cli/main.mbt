///|
priv suberror InputError {
  CannotRead(String)
  InvalidChecks(String)
}

///|
priv struct CommandResult {
  output : Json
  exit_code : Int32
}

///|
extern "js" fn read_file(path : String) -> FixedArray[String] =
  #| function(path) {
  #|   try {
  #|     const bytes = require("node:fs").readFileSync(path);
  #|     return ["", new TextDecoder("utf-8", { fatal: true }).decode(bytes)];
  #|   } catch (error) {
  #|     return [String(error.message), ""];
  #|   }
  #| }

///|
// Allow Node to flush reports written to an asynchronous stdout pipe.
extern "js" fn set_exit_code(code : Int32) -> Unit =
  #| function(code) { process.exitCode = code; }

///|
fn input(path : String) -> String raise InputError {
  let result = read_file(path)
  if result[0] == "" {
    result[1]
  } else {
    raise CannotRead(result[0])
  }
}

///|
fn print_usage() -> Unit {
  println(
    (
      #|Usage:
      #|  moon run cmd/cli -- schema SOURCE.json TARGET.json
      #|  moon run cmd/cli -- request OLD.json NEW.json PATH METHOD
      #|  moon run cmd/cli -- response OLD.json NEW.json PATH METHOD STATUS
      #|  moon run cmd/cli -- batch OLD.json NEW.json CHECKS.json
      #|
      #|Results go to stdout as JSON. Exit status: 0 compatible, 1 incompatible, 2 unknown or invalid input.
    ),
  )
}

///|
fn run(args : Array[String]) -> @moonwitness.ComparisonReport raise InputError {
  match args {
    [_, _, "schema", source, target] =>
      @moonwitness.compare_schemas_detailed(input(source), input(target))
    [_, _, "request", old, next, path, http_method] =>
      @moonwitness.compare_openapi_detailed(
        input(old),
        input(next),
        path,
        http_method,
        Request,
      )
    [_, _, "response", old, next, path, http_method, status] =>
      @moonwitness.compare_openapi_detailed(
        input(old),
        input(next),
        path,
        http_method,
        Response(status),
      )
    _ =>
      {
        verdict: Unknown("invalid arguments; use --help for usage"),
        diagnostic: None,
      }
  }
}

///|
fn single_result(report : @moonwitness.ComparisonReport) -> CommandResult {
  let exit_code = match report.verdict {
    Compatible => 0
    Incompatible(_) => 1
    Unknown(_) => 2
  }
  { output: report.to_json(), exit_code, }
}

///|
fn main {
  let args = @env.args()
  if args is [_, _, "--help" | "-h"] {
    print_usage()
    return
  }
  let result = try {
    match args {
      [_, _, "batch", old, next, checks] => run_batch(old, next, checks)
      _ => single_result(run(args))
    }
  } catch {
    CannotRead(reason) | InvalidChecks(reason) =>
      single_result({ verdict: Unknown(reason), diagnostic: None, })
  }
  println(result.output.stringify())
  set_exit_code(result.exit_code)
}
