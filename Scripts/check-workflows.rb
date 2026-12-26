# Checks who can reach the keys and write to the repository. Started by check-release-scripts.sh.
# Usage: ruby -ryaml check-workflows.rb release.yml check.yml
def wrong(text)
  abort("FAILED: #{text}")
end

release, check = ARGV.map { |file| YAML.load_file(file) }
jobs = release["jobs"]
sign, draft = jobs["sign"], jobs["draft"]
testing = check["jobs"]["check"]
secret = ->(part) { part.to_s.include?("secrets") }

wrong("the jobs are not check, sign and draft") unless jobs.keys == %w[check sign draft]
wrong("a job does not wait for the one before") unless sign["needs"] == "check" && draft["needs"] == %w[check sign]
wrong("signing does not wait for the approval") unless sign["environment"] == "release-signing"

outside = [check, release.reject { |key, _| key == "jobs" }, jobs["check"], draft]
wrong("something else names a secret") if [*outside, sign.reject { |key, _| key == "steps" }].any?(&secret)
wrong("something else names the environment") if outside.any? { |part| part.to_s.include?("release-signing") }
with = sign["steps"].select(&secret)
wrong("other steps have secrets") unless with.map { |step| step["name"] } == ["Sign", "Have Apple notarize it"]
wrong("a secret is in a command") if with.any? { |step| secret.(step.reject { |key, _| key == "env" }) }
wrong("a step has secrets of the other one") if with[0].to_s.include?("NOTARY") || with[1].to_s.include?("DEVELOPER_ID")
cleaning = sign["steps"].find { |step| step["run"].to_s.include?("sign-package.sh clean") }
wrong("the keys are not always deleted") unless cleaning && cleaning["if"] == "always()"

reads = [check, release].all? { |file| file["permissions"] == { "contents" => "read" } }
own = [jobs["check"], sign, testing].any? { |job| job.key?("permissions") }
wrong("the token can do more") unless reads && !own && draft["permissions"] == { "contents" => "write" }
actions = [sign, draft, testing].flat_map { |job| job["steps"] }.map { |step| step["uses"] }.compact
wrong("an action is not fixed to a commit") unless actions.all? { |name| name =~ /\Aactions\/[a-z-]+@[0-9a-f]{40}\z/ }
wrong("a job uses another Mac") unless [sign, testing].all? { |job| job["runs-on"] == "xcode-27" }
wait = sign["env"]["NOTARY_WAIT"][/\A(\d+)m\z/, 1].to_i
wrong("the job ends before the wait for Apple does") unless wait > 0 && sign["timeout-minutes"] >= wait + 15
alone = { "group" => "release-${{ github.ref }}", "cancel-in-progress" => false }
wrong("two runs for one tag could overlap") unless release["concurrency"] == alone
