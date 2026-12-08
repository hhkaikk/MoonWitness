///|
/// Compare a JSON payload using the same solver as the CLI.
#export_name("comparePayload")
pub fn compare_payload(
  old_document : String,
  new_document : String,
  path : String,
  http_method : String,
  response_status : String,
) -> String {
  let payload = if response_status.is_empty() {
    @moonwitness.Request
  } else {
    @moonwitness.Response(response_status)
  }
  @moonwitness.compare_openapi_detailed(
    old_document, new_document, path, http_method, payload,
  )
  .to_json()
  .stringify()
}

///|
/// Find shared JSON payloads using the same rules as the CLI.
#export_name("discoverPayloads")
pub fn discover_payloads(
  old_document : String,
  new_document : String,
) -> String {
  let result : Json = match
    @moonwitness.discover_openapi_checks(old_document, new_document) {
    Ok(checks) =>
      {
        "checks": Json::array(
          checks.map(check => {
            let item : Map[String, Json] = {
              "path": Json::string(check.path),
              "method": Json::string(check.http_method),
            }
            match check.payload {
              Request => item["kind"] = Json::string("request")
              Response(status) => {
                item["kind"] = Json::string("response")
                item["status"] = Json::string(status)
              }
            }
            Json::object(item)
          }),
        ),
      }
    Err(reason) => { "error": Json::string(reason) }
  }
  result.stringify()
}
