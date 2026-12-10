
# Remove instance keys from resource and module addresses.
def safe_address:
  gsub("\\[(\"([^\"\\\\]|\\\\.)*\"|[0-9]+)\\]"; "")
  | if test("^[a-zA-Z0-9_.-]+$") then .
    else error("Invalid resource address")
    end;

# Accept only recognised Terraform action combinations.
def valid_actions:
  . == ["no-op"] or
  . == ["create"] or
  . == ["update"] or
  . == ["delete"] or
  . == ["read"] or
  . == ["delete", "create"] or
  . == ["create", "delete"];

# Reject malformed or unsupported plan data.
if (.resource_changes | type) != "array" then
  error("Invalid Terraform plan: resource_changes must be an array")
else
  .
end

| [
    .resource_changes[]
    | if (.change.actions | valid_actions) then .
      else error("Unsupported Terraform action")
      end
    | select(.change.actions != ["no-op"])
    | {
        address: (.address | safe_address),
        actions: .change.actions
      }
  ] as $changes

| ($changes | map(select(.actions | index("create"))) | length) as $add
| ($changes | map(select(.actions | index("update"))) | length) as $update
| ($changes | map(select(.actions | index("delete"))) | length) as $delete
| ($changes | map(select(.actions | index("create") and index("delete"))) | length) as $replace
| ($changes | map(select(.actions == ["read"])) | length) as $read

| "Plan: \($add) to add, \($update) to change, \($delete) to destroy.",
  "Replacements: \($replace) (included in totals)",
  "Data reads: \($read)",
  "",
  (if ($changes | length) == 0 then
    "No resource changes."
  else
    $changes[] | "\(.address): \(.actions | join(", "))"
  end)
