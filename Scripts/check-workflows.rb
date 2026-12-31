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
build, sign, draft = jobs.values_at("build", "sign", "draft")
testing = check["jobs"]["check"]
secret = ->(part) { part.to_s.include?("secrets") }
# What a step runs, without comments, so that a command in one does not count. Only for what must be there: GitHub fills in
# a secret in a comment too.
code = ->(step) { step["run"].to_s.gsub(/(?<![^\s;&|()])#.*/, "") }
# Where a script runs a command: at the start of a line, or after a sign such as `|` that is not in quotes. Behind echo, it
# would only be printed.
executed = lambda do |script, text|
  /^(?:(?:[^"\n]|"[^"\n]*")*?[;&|({])? *(?:if |exec )?(?:\.\/Scripts\/)?(#{Regexp.escape(text)})/.match(script)&.begin(1)
end
runs = ->(job, text) { job["steps"].index { |step| executed.(code.(step), text) } }
# The number of the step, and the place in it.
at = lambda do |job, text|
  step = runs.(job, text)
  step && [step, executed.(code.(job["steps"][step]), text)]
end
ordered = ->(places) { places.each_cons(2).all? { |a, b| (a <=> b) == -1 } }
uses = ->(job, name) { job["steps"].select { |step| step["uses"].to_s.start_with?("actions/#{name}@") } }

# YAML reads the word `on` as true.
wrong("a release starts from something else than a person") unless release[true] == { "workflow_dispatch" => nil }
wrong("the checks start from something else") unless check[true] == { "push" => { "branches" => ["**"] } }
# With the branch in the name, a push never cancels the check of another branch.
wrong("a push could cancel the check of another branch, or wait behind an older one") unless
  check["concurrency"] == { "group" => "check-${{ github.ref }}", "cancel-in-progress" => true } && !testing.key?("concurrency")
wrong("the jobs are not build, sign and draft") unless jobs.keys == %w[build sign draft] && check["jobs"].keys == %w[check]
wrong("a job does not wait for the one before") unless !build.key?("needs") && sign["needs"] == "build" && draft["needs"] == %w[build sign]
wrong("a job can go on after a failure") if [build, sign, draft, testing].any? { |job| job.key?("if") || job.to_s.include?("continue-on-error") }
wrong("signing does not wait for the approval") unless sign["environment"] == "release-signing"

outside = [check, release.reject { |key, _| key == "jobs" }, build, draft]
wrong("something else names a secret") if [*outside, sign.reject { |key, _| key == "steps" }].any?(&secret)
wrong("something else names the environment") if outside.any? { |part| part.to_s.include?("release-signing") }
with = sign["steps"].select(&secret)
wrong("other steps have secrets") unless with.map { |step| step["name"] } == ["Sign", "Have Apple notarize it"]
wrong("a secret is in a command") if with.any? { |step| secret.(step.reject { |key, _| key == "env" }) }
wrong("a step has secrets of the other one") if with[0].to_s.include?("NOTARY") || with[1].to_s.include?("DEVELOPER_ID")

reads = [check, release].all? { |file| file["permissions"] == { "contents" => "read" } }
wrong("the token can do more") unless reads && !testing.key?("permissions") && draft["permissions"] == { "contents" => "write", "actions" => "read" } &&
  [build, sign].all? { |job| job["permissions"] == { "contents" => "read", "actions" => "read" } }
actions = [build, sign, draft, testing].flat_map { |job| job["steps"] }.map { |step| step["uses"] }.compact
wrong("an action is not fixed to a commit") unless actions.all? { |name| name =~ /\Aactions\/[a-z-]+@[0-9a-f]{40}\z/ }
# Only the check of a push can go to our virtual Mac. A release is built and signed on GitHub's own.
wrong("a job uses another machine") unless build["runs-on"] == "xcode-27" && sign["runs-on"] == "macos-26-intel" && draft["runs-on"] == "ubuntu-24.04" &&
  testing["runs-on"] == "${{ vars.CHECK_RUNNER || 'xcode-27' }}"
# The Xcode of the build is not on the machine that signs, and that would show only after the approval.
wrong("the signing asks for an Xcode of its own") if sign.to_s.include?("DEVELOPER_DIR") || release.fetch("env", {}).to_s.include?("DEVELOPER_DIR")
wanted = [build, testing].map { |job| [job["env"]["DEVELOPER_DIR"], job.to_s[/!= \\?"(Xcode [\d.]+)/, 1]] }
wrong("the release is built with another Xcode than the check") unless wanted.uniq.length == 1 && wanted.flatten.all?
# In every workflow, so that no other one can reach the virtual Mac: by its label, the variable, or a machine that is not known here.
every = Dir.children(folder).map { |name| [name, YAML.load_file(File.join(folder, name))] }
named = every.map { |name, file| [name, file.to_s.scan(/CHECK_RUNNER|ospark-virtual-mac/).length] }.reject { |_, count| count.zero? }
wrong("something else names the virtual Mac, or the variable for it") unless named == [["check.yml", 1]]
every.each do |name, file|
  file["jobs"].each_value do |job|
    next if name == "check.yml" && job == testing
    wrong("a job in #{name} uses a machine that is not known here") unless %w[xcode-27 macos-26-intel ubuntu-24.04].include?(job["runs-on"])
  end
end

# The commit is fixed before any code of the repository runs, and every job uses that one.
[build, testing].each do |job|
  position = job["steps"].index { |step| step["id"] == "source" }
  place = job["steps"].index(uses.(job, "checkout")[0])
  wrong("the commit is not read right after the checkout") unless position && position == place + 1 && uses.(job, "checkout").length == 1 &&
    job["steps"][place]["with"] == { "persist-credentials" => false } &&
    ['commit="$(git rev-parse HEAD)"', '"$GITHUB_SHA^{commit}"'].all? { |text| code.(job["steps"][position]).include?(text) }
end
outputs = build["outputs"].map { |name, value| [name, value[/steps\.(\w+)\.outputs\.#{name} /, 1]] }.to_h
wrong("the outputs come from other steps") unless outputs == { "version" => "package", "commit" => "source", "checksum" => "package" }
commit = { "ref" => "${{ needs.build.outputs.commit }}", "persist-credentials" => false }
wrong("a job checks out something else than the built commit") unless [sign, draft].all? { |job| uses.(job, "checkout").map { |step| step["with"] } == [commit] }

# A release is built only from a commit whose check passed, and only after its tag was looked at.
before = ["check-release.sh", "check-tested.sh", "make package", "check-package-contents.sh"].map { |command| at.(build, command) }
wrong("a step before the package is kept is missing, or in another order") unless before.all? && ordered.(before) &&
  before.map(&:first).each_cons(2).all? { |a, b| b == a + 1 }
tagged = build["steps"][before[0][0]]
wrong("a release can start on a branch") unless tagged["env"]["TAG"] == "${{ github.ref_name }}" &&
  tagged["run"].lines[0].match?(/\A\[\[ "\$GITHUB_REF_TYPE" == tag \]\] \|\| \{ echo "[^"]+"; exit 1; \}\n\z/) &&
  tagged["run"].lines[1..-1] == [%(./Scripts/check-release.sh "$TAG"\n)]
asked = build["steps"][before[1][0]]
wrong("another commit is asked about") unless asked["env"] == { "GH_TOKEN" => "${{ github.token }}", "COMMIT" => "${{ steps.source.outputs.commit }}" } &&
  asked["run"] == './Scripts/check-tested.sh "$COMMIT" | tee -a "$GITHUB_STEP_SUMMARY"'
# Without it, a pipe hides a failure before it.
wrong("a failure before a pipe does not count") unless [release, testing].all? { |part| part["defaults"] == { "run" => { "shell" => "bash" } } } &&
  [build, sign, draft].none? { |job| job.key?("defaults") } && [build, sign, draft, testing].all? { |job| job["steps"].none? { |step| step.key?("shell") } }
# Its last command proves that it did not change.
kept = build["steps"].index(uses.(build, "upload-artifact")[0])
looked = build["steps"][before.last[0]]
wrong("the package is not kept right after it was looked at") unless kept == before.last[0] + 1 && kept == build["steps"].length - 1 &&
  looked["env"]["CHECKSUM"] == "${{ steps.package.outputs.checksum }}" && looked["run"].rstrip.end_with?('echo "$CHECKSUM  $package" | shasum -a 256 -c -')
# GitHub's Mac can have an older macOS than the tools need.
wrong("the release starts what it built") if build.to_s =~ /make (check|test|live)|without-windows|sudo|swift test/ || !looked["run"].include?(" --not-started\n")

made, installed = runs.(testing, "make package"), runs.(testing, "sudo installer")
wrong("the package is not installed right after it was made") unless made && installed == made + 1
script = code.(testing["steps"][installed])
wrong("the installed package is not compared with the made one") unless script.scan("shasum -a 256 -c").length == 2 &&
  script.rstrip.end_with?('echo "$CHECKSUM  $package" | shasum -a 256 -c -')
parts = [executed.(script, "shasum -a 256 -c"), executed.(script, "check-package-contents.sh"), script.index("-pkg \"$package\""), script.rindex("shasum -a 256 -c")]
# Whole lines, so that a comment does not count.
stopped = [
  /\Aif sudo installer -pkg "\$package" -target \/ 2>&1 \| tee "\$said"; then fail "[^"]+"; fi\z/,
  /\A\[\[ "\$\(other\)" == "\$kept" \]\] \|\| fail "[^"]+"\z/
].map { |whole| script.lines.index { |line| line.strip.match?(whole) } }
wrong("nothing checks that the installer stops for another program") unless stopped.all? && stopped[0] < stopped[1]
wrong("the commands of the installation are in another order") unless parts.all? && parts.each_cons(2).all? { |a, b| a < b }

needed = ["make check", "check-signing.sh", "make package", "sudo installer"].map { |command| at.(testing, command) }
wrong("a check is missing, or in another order") unless needed.all? && ordered.(needed)
# Everything always runs.
conditions = testing["steps"].each_with_index.select { |step, _| step.key?("if") }.map { |step, index| [index, step["if"]] }
last = testing["steps"].length - 1
wrong("a check can be left out") unless conditions == [[last, "always()"]] &&
  runs.(testing, "list-skipped-tests.sh") == last
wrong("a failed command does not count") if [build, sign, draft, testing].any? { |job| job["steps"].any? { |step| step["run"].to_s =~ /\|\| *(true|:)(\s|$)/ } }

# Every job on a Mac asks GitHub itself about the machine first, and hands the answer to the scripts that rely on it.
machine = { "MACHINE" => "${{ runner.environment }}" }
first = [sign, testing, build].map { |job| job["steps"][0] }
wrong("a job does not start with the question about the machine") unless first.map { |step| step["env"] } == [machine] * 3 && first[2]["run"] == first[0]["run"] &&
  first[0]["run"].start_with?('[[ "$MACHINE" == github-hosted ]] || { echo ') && first.all? { |step| step["run"].rstrip.end_with?("; exit 1; }") } &&
  first[1]["run"].include?('virtual="$(/usr/sbin/sysctl -n kern.hv_vmm_present)" ||') &&
  first[1]["run"].include?('[[ "$virtual" == 1 && "$MACHINE" == github-hosted ]] ||' + "\n") &&
  first[1]["run"].include?('[[ "$virtual" == 1 && "$MACHINE" == self-hosted && -f "$mark" ]] ||' + "\n")
ask = './Scripts/throwaway-mac.sh "$MACHINE" || '
wrong("something is installed before the question about the machine") unless testing["steps"][installed]["env"].merge(machine) == testing["steps"][installed]["env"] &&
  script.include?("\n" + ask + "fail ") && script.index(ask) < script.index("sudo")
trial = testing["steps"][needed[1][0]]
wrong("the signing is not tried in full") unless trial["name"] == "Try the signing" && trial["env"].merge(machine) == trial["env"] &&
  trial["run"].start_with?(ask + "{ echo ") && trial["run"].lines[0].rstrip.end_with?("; exit 1; }") &&
  trial["run"].rstrip.end_with?("\n" + './Scripts/check-signing.sh full "$MACHINE" "$certificates"')
wrong("the signing does not know the machine") unless with[0]["env"].merge(machine) == with[0]["env"] && with[0]["run"].rstrip.end_with?(' "signed/$PACKAGE" "$MACHINE"')

order = [
  ["the checksum of the built package is not checked before the signing", "shasum -a 256 -c"],
  ["the tag is not checked again before the signing", "check-release.sh"],
  ["the check is not asked about again before the signing", 'check-tested.sh "$COMMIT"'],
  ["the package is not signed", "sign-package.sh sign"],
  ["the package is not notarized", "sign-package.sh notarize"],
  ["the keys are not deleted", "sign-package.sh clean"],
  ["the signed package is not compared with the built one", "compare-packages.sh"],
  ["macOS is not asked about the signed package", "check-signed-package.sh"],
  ["the signed package gets no checksum", 'echo "checksum=']
].map { |text, command| [text, at.(sign, command)] }
order.each { |text, found| wrong(text) unless found }
wrong("the steps of the signing are in another order") unless ordered.(order.map(&:last))
clean = order.assoc("the keys are not deleted")[1][0]
built = "${{ needs.build.outputs.commit }}"
again = sign["steps"][order.assoc("the check is not asked about again before the signing")[1][0]]
# Whole lines, so that a comment does not count.
wrong("the check is not asked about again before the signing") unless again["env"]["COMMIT"] == built &&
  again["run"].lines.map(&:strip) == ['./Scripts/check-release.sh "$TAG"', './Scripts/check-tested.sh "$COMMIT"']
again = draft["steps"][-2]
wrong("the check is not asked about again before the draft") unless
  again["run"] == './Scripts/check-tested.sh "$COMMIT"' && again["env"]["COMMIT"] == built && runs.(draft, "draft-release.sh") == draft["steps"].length - 1
wrong("the keys are not always deleted") unless sign["steps"][0]["id"] == "machine" &&
  sign["steps"][clean]["if"] == "always() && steps.machine.outcome == 'success'"
others = sign["steps"].each_with_index.reject { |_, index| index == clean }.map(&:first)
wrong("a step of a release can be left out") if [*others, *build["steps"], *draft["steps"]].any? { |step| step.key?("if") }

up = ->(job) { uses.(job, "upload-artifact").map { |step| step["with"].values_at("name", "path", "retention-days") } }
down = ->(job) { uses.(job, "download-artifact").map { |step| step["with"] } }
wrong("another file is uploaded, or kept longer") unless
  up.(testing).empty? && up.(build) == [["built-package", ".build/package/gather-windows-${{ steps.package.outputs.version }}.pkg", 7]] &&
  up.(sign) == [["signed-package", "signed/${{ env.PACKAGE }}", 1]] && up.(draft).empty? &&
  sign["env"]["PACKAGE"] == "gather-windows-${{ needs.build.outputs.version }}.pkg"
tests = %w[SIGN_WITHOUT_TIMESTAMP CODESIGN PRODUCTSIGN NOTARYTOOL STAPLER GITHUB_JOB]
wrong("a release uses something that is only for tests") if tests.any? { |name| [release, check].any? { |file| file.to_s.include?(name) } }
wrong("another file is downloaded") unless down.(sign) == [{ "name" => "built-package", "path" => "built" }] &&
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
# With a minute for all the rest.
apple = time.("NOTARY_SUBMIT") + time.("NOTARY_WAIT") + 3 * time.("NOTARY_ANSWER") + tries * time.("NOTARY_ANSWER") + (tries - 1) * time.("STAPLE_PAUSE") + 60
limits = with.map { |step| step["timeout-minutes"].to_i }
wrong("the signing step ends before its commands do") unless limits[0] * 60 >= signing
wrong("NOTARY_PAUSE is not a time") unless time.("NOTARY_PAUSE").to_i.positive?
wrong("the step for Apple ends before the waits do") unless tries.positive? && limits[1] * 60 > apple
every = sign["steps"].map { |step| step["timeout-minutes"] }
wrong("a step of the signing job has no time limit") unless every.all? { |limit| limit.is_a?(Integer) && limit.positive? }
wrong("the job ends before its steps do") unless sign["timeout-minutes"] >= every.sum + 5

alone = { "group" => "release-${{ github.ref }}", "cancel-in-progress" => false }
wrong("two runs for one tag could overlap") unless release["concurrency"] == alone
