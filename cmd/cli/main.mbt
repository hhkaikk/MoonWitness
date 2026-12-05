///|
priv suberror InputError {
  CannotRead(String)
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
      #|
      #|Results go to stdout as JSON. Exit status: 0 compatible, 1 incompatible, 2 unknown or invalid input.
    ),
  )
}

///|
fn run(args : Array[String]) -> @moonwitness.Verdict raise InputError {
  match args {
    [_, _, "schema", source, target] =>
      @moonwitness.compare_schemas(input(source), input(target))
    [_, _, "request", old, next, path, http_method] =>
      @moonwitness.compare_openapi(
        input(old),
        input(next),
        path,
        http_method,
        Request,
      )
    [_, _, "response", old, next, path, http_method, status] =>
      @moonwitness.compare_openapi(
        input(old),
        input(next),
        path,
        http_method,
        Response(status),
      )
    _ => @moonwitness.Unknown("invalid arguments; use --help for usage")
  }
}

///|
fn main {
  let args = @env.args()
  if args is [_, _, "--help" | "-h"] {
    print_usage()
    return
  }
  let result = run(args) catch {
    CannotRead(reason) => @moonwitness.Unknown(reason)
  }
  println(result.to_json().stringify())
  match result {
    Compatible => ()
    Incompatible(_) => @env.exit(1)
    Unknown(_) => @env.exit(2)
  }
}
