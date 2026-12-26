# Checks who can reach the keys and write to the repository, and that nothing is signed or published untested.
# Started by check-release-scripts.sh.
# Usage: ruby -ryaml check-workflows.rb FOLDER   The folder has check.yml and tools-release.yml.
def wrong(text)
  abort("FAILED: #{text}")
end

# A time like 30m, in seconds.
def seconds(text)
  match = /\A([1-9]\d*)([smh])\z/.match(text.to_s) or wrong("a time is not like 30m: #{text.inspect}")
  match[1].to_i * { "s" => 1, "m" => 60, "h" => 3600 }[match[2]]
end

folder = ARGV.fetch(0)
release, check = %w[tools-release.yml check.yml].map { |name| YAML.load_file(File.join(folder, name)) }
# GitHub knows a workflow by its file name, on every branch. Those of the original project are turned off in this repository,
# so a file with such a name would never run.
original = %w[canary.yml ci.yml draft-pr.yml greetings.yml release.yml website.yml]
taken = Dir.children(folder) & original
wrong("#{taken.join(", ")}: the original project uses this file name, and its workflow is turned off") unless taken.empty?
Dir.children(folder).each do |name|
  next if %w[tools-release.yml check.yml].include?(name)
  text = File.read(File.join(folder, name))
  wrong("another workflow, #{name}, names a secret, the environment or may write") if text =~ /secrets|environment|write/
end

jobs = release["jobs"]
sign, draft = jobs["sign"], jobs["draft"]
testing = check["jobs"]["check"]
secret = ->(part) { part.to_s.include?("secrets") }
# Where a command is: the number of the step, and the place in it.
at = lambda do |job, text|
  step = job["steps"].index { |one| one["run"].to_s.include?(text) }
  step && [step, job["steps"][step]["run"].index(text)]
end
ordered = ->(places) { places.each_cons(2).all? { |a, b| (a <=> b) == -1 } }
runs = ->(job, text) { job["steps"].index { |step| step["run"].to_s.include?(text) } }
uses = ->(job, name) { job["steps"].select { |step| step["uses"].to_s.start_with?("actions/#{name}@") } }

# YAML reads the word `on` as true.
wrong("a release starts from something else than a tag tools-v*") unless release[true] == { "push" => { "tags" => ["tools-v*"] } }
wrong("the checks start from something else") unless check[true].keys == %w[push workflow_call] && check[true]["push"] == { "branches" => ["ospark"] }
outputs = check[true]["workflow_call"]["outputs"].map { |name, output| [name, output["value"]] }.to_h
wrong("the outputs of check.yml are not those of its job") unless
  outputs == %w[version commit checksum].map { |name| [name, "${{ jobs.check.outputs.#{name} }}"] }.to_h
wrong("the jobs are not check, sign and draft") unless jobs.keys == %w[check sign draft]
wrong("the first job is not check.yml") unless jobs["check"] == { "uses" => "./.github/workflows/check.yml", "with" => { "release" => "${{ github.ref_name }}" } }
wrong("a job does not wait for the one before") unless sign["needs"] == "check" && draft["needs"] == %w[check sign]
wrong("a job can go on after a failure") if [sign, draft, testing].any? { |job| job.key?("if") || job.to_s.include?("continue-on-error") }
wrong("signing does not wait for the approval") unless sign["environment"] == "release-signing"

outside = [check, release.reject { |key, _| key == "jobs" }, jobs["check"], draft]
wrong("something else names a secret") if [*outside, sign.reject { |key, _| key == "steps" }].any?(&secret)
wrong("something else names the environment") if outside.any? { |part| part.to_s.include?("release-signing") }
with = sign["steps"].select(&secret)
wrong("other steps have secrets") unless with.map { |step| step["name"] } == ["Sign", "Have Apple notarize it"]
wrong("a secret is in a command") if with.any? { |step| secret.(step.reject { |key, _| key == "env" }) }
wrong("a step has secrets of the other one") if with[0].to_s.include?("NOTARY") || with[1].to_s.include?("DEVELOPER_ID")

reads = [check, release].all? { |file| file["permissions"] == { "contents" => "read" } }
own = [jobs["check"], sign, testing].any? { |job| job.key?("permissions") }
wrong("the token can do more") unless reads && !own && draft["permissions"] == { "contents" => "write" }
actions = [sign, draft, testing].flat_map { |job| job["steps"] }.map { |step| step["uses"] }.compact
wrong("an action is not fixed to a commit") unless actions.all? { |name| name =~ /\Aactions\/[a-z-]+@[0-9a-f]{40}\z/ }
wrong("a job uses another Mac") unless [sign, testing].all? { |job| job["runs-on"] == "xcode-27" }

# The commit is fixed before any code of the repository runs, and every job uses that one.
position = testing["steps"].index { |step| step["id"] == "source" }
place = testing["steps"].index(uses.(testing, "checkout")[0])
wrong("the commit is not read right after the checkout") unless position && position == place + 1
outputs = testing["outputs"].map { |name, value| [name, value[/steps\.(\w+)\.outputs\.#{name} /, 1]] }.to_h
wrong("the outputs come from other steps") unless outputs == { "version" => "package", "commit" => "source", "checksum" => "package" }
commit = { "ref" => "${{ needs.check.outputs.commit }}", "persist-credentials" => false }
wrong("a job checks out something else than the tested commit") unless [sign, draft].all? { |job| uses.(job, "checkout").map { |step| step["with"] } == [commit] }

# The package is kept only after its installation passed, and the last command there proves that it did not change.
made, kept = runs.(testing, "make package"), testing["steps"].index(uses.(testing, "upload-artifact")[0])
installed = runs.(testing, "sudo installer")
wrong("the package is not kept right after its installation passed") unless made && installed == made + 1 && kept == installed + 1
script = testing["steps"][installed]["run"]
wrong("the installed package is not compared with the kept one") unless script.scan("shasum -a 256 -c").length == 2 &&
  script.rstrip.end_with?('echo "$CHECKSUM  $package" | shasum -a 256 -c -')
parts = [script.index("shasum -a 256 -c"), script.index("check-package-contents.sh"), script.index("-pkg \"$package\""), script.rindex("shasum -a 256 -c")]
wrong("the commands of the installation are in another order") unless parts.all? && parts.each_cons(2).all? { |a, b| a < b }

needed = ["check-release.sh", "make check", "check-signing.sh", "make package", "sudo installer"].map { |command| at.(testing, command) }
wrong("a check is missing, or in another order") unless needed.all? && ordered.(needed)
# Only a release checks its tag and keeps the package. Everything else always runs.
conditions = testing["steps"].each_with_index.select { |step, _| step.key?("if") }.map { |step, index| [index, step["if"]] }
last = testing["steps"].length - 1
wrong("a check can be left out") unless conditions == [[needed[0][0], "inputs.release"], [kept, "inputs.release"], [last, "always()"]] &&
  runs.(testing, "list-skipped-tests.sh") == last
wrong("a failed command does not count") if [sign, draft, testing].any? { |job| job["steps"].any? { |step| step["run"].to_s =~ /\|\| *(true|:)(\s|$)/ } }

# Both jobs ask GitHub itself about the machine first, and hand the answer to the scripts that rely on it.
machine = { "MACHINE" => "${{ runner.environment }}" }
wrong("a job does not start with the question about the machine") unless [sign, testing].all? do |job|
  job["steps"][0]["env"] == machine && job["steps"][0]["run"].start_with?('[[ "$MACHINE" == github-hosted ]] || { echo ') && job["steps"][0]["run"].end_with?("; exit 1; }")
end
trial = testing["steps"][needed[2][0]]
wrong("the signing is not tried in full") unless trial["name"] == "Try the signing" && trial["env"].merge(machine) == trial["env"] &&
  trial["run"].start_with?('[[ "$MACHINE" == github-hosted ]] || { echo ') && trial["run"].lines[0].rstrip.end_with?("; exit 1; }") &&
  trial["run"].rstrip.end_with?("\n" + './Scripts/check-signing.sh full "$MACHINE" "$certificates"')
wrong("the signing does not know the machine") unless with[0]["env"].merge(machine) == with[0]["env"] && with[0]["run"].rstrip.end_with?(' "signed/$PACKAGE" "$MACHINE"')

order = [
  ["the tested checksum is not checked before the signing", "shasum -a 256 -c"],
  ["the tag is not checked again before the signing", "check-release.sh"],
  ["the package is not signed", "sign-package.sh sign"],
  ["the package is not notarized", "sign-package.sh notarize"],
  ["the keys are not deleted", "sign-package.sh clean"],
  ["the signed package is not compared with the tested one", "compare-packages.sh"],
  ["macOS is not asked about the signed package", "check-signed-package.sh"],
  ["the signed package gets no checksum", "checksum="]
].map { |text, command| [text, at.(sign, command)] }
order.each { |text, found| wrong(text) unless found }
wrong("the steps of the signing are in another order") unless ordered.(order.map(&:last))
wrong("the keys are not always deleted") unless sign["steps"][0]["id"] == "machine" &&
  sign["steps"][order[4][1][0]]["if"] == "always() && steps.machine.outcome == 'success'"
others = sign["steps"].each_with_index.reject { |_, index| index == order[4][1][0] }.map(&:first)
wrong("a step of a release can be left out") if [*others, *draft["steps"]].any? { |step| step.key?("if") }

up = ->(job) { uses.(job, "upload-artifact").map { |step| step["with"].values_at("name", "path", "retention-days") } }
down = ->(job) { uses.(job, "download-artifact").map { |step| step["with"] } }
wrong("another file is uploaded, or kept longer") unless
  up.(testing) == [["tested-package", ".build/package/gather-windows-${{ steps.package.outputs.version }}.pkg", 7]] &&
  up.(sign) == [["signed-package", "signed/${{ env.PACKAGE }}", 1]] && up.(draft).empty? &&
  sign["env"]["PACKAGE"] == "gather-windows-${{ needs.check.outputs.version }}.pkg"
tests = %w[SIGN_WITHOUT_TIMESTAMP CODESIGN PRODUCTSIGN NOTARYTOOL STAPLER GITHUB_JOB]
wrong("a release uses something that is only for tests") if tests.any? { |name| [release, check].any? { |file| file.to_s.include?(name) } }
wrong("another file is downloaded") unless down.(sign) == [{ "name" => "tested-package", "path" => "tested" }] &&
  down.(draft) == [{ "name" => "signed-package", "path" => "signed" }]
wrong("the signed file is uploaded before it is checked") unless sign["steps"].index(uses.(sign, "upload-artifact")[0]) > order.last[1][0]
wrong("the checksum of the draft is not that of the signed package") unless
  sign["outputs"] == { "checksum" => "${{ steps.signed.outputs.checksum }}" } && sign["steps"][order.last[1][0]]["id"] == "signed" &&
  draft["steps"].last["env"]["CHECKSUM"] == "${{ needs.sign.outputs.checksum }}"

# Every limit of sign-package.sh together, so that it ends and deletes the keys before GitHub stops it.
time = ->(name) { seconds(sign["env"][name]) }
tries = sign["env"]["STAPLE_TRIES"].to_i
# 14 commands, a second try for the two that sign, and two minutes for all the rest.
signing = 16 * time.("SIGNING_LIMIT") + 2 * time.("SIGNING_PAUSE") + time.("TRUSTD_PAUSE") + 120
apple = time.("NOTARY_SUBMIT") + time.("NOTARY_WAIT") + 3 * time.("NOTARY_ANSWER") + tries * time.("NOTARY_ANSWER") + (tries - 1) * time.("STAPLE_PAUSE")
limits = with.map { |step| step["timeout-minutes"].to_i }
wrong("the signing step ends before its commands do") unless limits[0] * 60 >= signing
wrong("the step for Apple ends before the waits do") unless tries.positive? && limits[1] * 60 > apple
every = sign["steps"].map { |step| step["timeout-minutes"] }
wrong("a step of the signing job has no time limit") unless every.all? { |limit| limit.is_a?(Integer) && limit.positive? }
wrong("the job ends before its steps do") unless sign["timeout-minutes"] >= every.sum + 5

alone = { "group" => "release-${{ github.ref }}", "cancel-in-progress" => false }
wrong("two runs for one tag could overlap") unless release["concurrency"] == alone
