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
