#!/usr/bin/env ruby
# frozen_string_literal: true

# Flavour release inventory for the metanorma organization.
#
# Reads flavors.yml (the canonical roster of public and private flavours) and
# reports, per flavour, the version on the default branch, the latest release
# tag, unreleased commits since that tag, and the latest release workflow run.
#
# With --check it also audits the roster against the organization: flavour
# repositories that have a release workflow but are missing from the roster,
# roster entries whose workflow disappeared or changed channel, and flavour
# repositories that have no release workflow at all.
#
# Usage:
#   ruby flavor_release_inventory.rb                 # inventory table
#   ruby flavor_release_inventory.rb --json          # JSON output
#   ruby flavor_release_inventory.rb --check         # drift check (exit 1 on drift)
#   ruby flavor_release_inventory.rb --check --json
#
# Authentication: GH_TOKEN / GITHUB_TOKEN, or `gh auth token` when available.
# The token must read the metanorma organization to see private flavours.

require "json"
require "net/http"
require "optparse"
require "uri"
require "yaml"

module FlavorReleaseInventory
  API_ROOT = "https://api.github.com"
  RAW_ROOT = "https://raw.githubusercontent.com"
  USER_AGENT = "metanorma-flavor-release-inventory"

  BUMP_SUBJECT = /\A(
      bump\b |
      bump\s+.*\s+to\s+\d |
      chore\(release\) |
      merge\s+pull\s+request\s+#\d+\s+from\s+\S+\/(?:bump|release)
    )/ix

  class Error < StandardError; end

  class Client
    def initialize(token)
      @token = token
    end

    def get_json(url)
      code, body = request(url, "application/vnd.github+json")
      data = begin
        JSON.parse(body)
      rescue JSON::ParserError
        nil
      end
      [code, data, body]
    end

    def raw_status(url)
      request(url, "text/plain", raw: true)[0]
    end

    def raw_text(url)
      code, body = request(url, "text/plain", raw: true)
      [code, body]
    end

    private

    def request(url, accept, raw: false)
      uri = URI(url)
      req = Net::HTTP::Get.new(uri)
      req["Authorization"] = "Bearer #{@token}"
      req["Accept"] = accept
      req["User-Agent"] = USER_AGENT
      res = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                            open_timeout: 20, read_timeout: 60) do |http|
        http.request(req)
      end
      [res.code.to_i, res.body.to_s]
    rescue StandardError => e
      raise Error, "#{url}: #{e.class}: #{e.message}" unless raw

      [0, ""]
    end
  end

  class Inventory
    attr_reader :roster, :org, :client

    def initialize(roster:, token:, org: nil)
      @roster = roster
      @org = org || roster["organization"] || "metanorma"
      @client = Client.new(token)
      @raw_cache = {}
    end

    def entries
      roster.fetch("repositories", [])
    end

    def retired_ids
      roster.fetch("retired", []).map { |r| r["id"] }
    end

    def inventory
      rows = parallel_map(entries) { |entry| inspect_entry(entry) }
      rows.sort_by { |r| [channel_order(r[:channel]), r[:id]] }
    end

    def check
      findings = { drift: [], gaps: [], roster_problems: [], notices: [] }
      rows = inventory
      inaccessible = rows.select { |r| r[:unverifiable] }
      findings[:notices] <<
        "#{inaccessible.size} roster entries not verifiable with this token " \
        "(private repositories the token cannot read)" unless inaccessible.empty?

      rows.each do |row|
        next if row[:unverifiable]

        if row[:workflow_missing]
          findings[:roster_problems] <<
            "#{row[:repo]}: workflow #{row[:workflow]} not found"
        end
        next unless row[:opposite_workflow]

        findings[:roster_problems] <<
          "#{row[:repo]}: roster says #{row[:channel]} (#{row[:workflow]}) " \
          "but #{row[:opposite_workflow]} is also present"
      end

      discover(findings)
      findings
    end

    private

    def channel_order(channel)
      channel == "github-packages" ? 0 : 1
    end

    def parallel_map(items, workers: 4, &block)
      queue = Queue.new
      items.each { |i| queue << i }
      results = []
      mutex = Mutex.new
      threads = Array.new([workers, items.size].min) do
        Thread.new do
          loop do
            item = begin
              queue.pop(true)
            rescue ThreadError
              break
            end
            result = block.call(item)
            mutex.synchronize { results << result }
          end
        end
      end
      threads.each(&:join)
      results
    end

    def inspect_entry(entry)
      repo = entry["repo"] || "#{org}/metanorma-#{entry["id"]}"
      base = {
        id: entry["id"], gem: entry["gem"], repo: repo,
        channel: entry["channel"], workflow: entry["workflow"],
        input: entry["input"], public: entry["channel"] == "rubygems",
        errors: []
      }

      code, meta, = client.get_json("#{API_ROOT}/repos/#{repo}")
      unless code == 200 && meta.is_a?(Hash)
        base[:unverifiable] = true
        base[:status] = code == 404 ? "unverifiable" : "api error #{code}"
        base[:errors] << "repo API #{code}" unless code == 404
        return base
      end

      base[:default_branch] = meta["default_branch"]
      base[:archived] = meta["archived"]
      base[:private] = meta["private"]
      unless base[:archived]
        base[:version] = fetch_version(repo, entry, base[:default_branch])
        tag = fetch_latest_tag(repo)
        base[:tag] = tag
        base[:ahead], base[:latest_unreleased] =
          fetch_unreleased(repo, base[:default_branch], tag)
        run_info = fetch_latest_run(repo, entry["workflow"])
        base.merge!(run_info)
        base[:opposite_workflow] = find_opposite_workflow(repo, entry, base[:default_branch])
      end
      base[:status] = status_for(base)
      base
    rescue Error => e
      base[:errors] << e.message
      base[:status] = "error"
      base
    end

    def fetch_version(repo, entry, branch)
      path = entry["version_file"]
      return nil unless path

      code, body = client.raw_text("#{RAW_ROOT}/#{repo}/#{branch}/#{path}")
      return nil unless code == 200

      match = body.match(/VERSION\s*=\s*["']([^"']+)["']/)
      match && match[1]
    end

    def fetch_latest_tag(repo)
      code, tags, = client.get_json("#{API_ROOT}/repos/#{repo}/tags?per_page=100")
      return nil unless code == 200 && tags.is_a?(Array)

      versions = tags.filter_map do |tag|
        name = tag["name"].to_s
        next unless name.match?(/\Av?\d+(\.\d+)+([.\-+][0-9A-Za-z.\-]+)?\z/)

        begin
          [Gem::Version.new(name.sub(/\Av/, "")), name, tag.dig("commit", "sha")]
        rescue ArgumentError
          nil
        end
      end
      best = versions.max_by(&:first)
      best && { name: best[1], sha: best[2] }
    end

    def fetch_unreleased(repo, branch, tag)
      return [nil, nil] unless tag

      url = "#{API_ROOT}/repos/#{repo}/compare/" \
            "#{URI.encode_www_form_component(tag[:name])}..." \
            "#{URI.encode_www_form_component(branch)}?per_page=100"
      code, data, = client.get_json(url)
      return [nil, nil] unless code == 200 && data.is_a?(Hash)

      commits = Array(data["commits"]).reject do |commit|
        subject = commit.dig("commit", "message").to_s.lines.first.to_s.strip
        subject.match?(BUMP_SUBJECT)
      end
      latest = commits.last
      subject = latest && latest.dig("commit", "message").to_s.lines.first.to_s.strip
      [commits.size, subject]
    end

    def fetch_latest_run(repo, workflow)
      code, data, = client.get_json(
        "#{API_ROOT}/repos/#{repo}/actions/workflows/" \
        "#{URI.encode_www_form_component(workflow)}/runs?per_page=1"
      )
      if code == 404
        return { workflow_missing: true, run: nil }
      end
      return { run: nil } unless code == 200 && data.is_a?(Hash)

      { run: Array(data["workflow_runs"]).first, workflow_missing: false }
    end

    def find_opposite_workflow(repo, entry, branch)
      opposite = entry["channel"] == "rubygems" ? "release_github_packages.yml" : "release.yml"
      return nil if opposite == entry["workflow"]

      code = client.raw_status(
        "#{RAW_ROOT}/#{repo}/#{branch}/.github/workflows/#{opposite}"
      )
      code == 200 ? opposite : nil
    end

    def status_for(row)
      return "unverifiable" if row[:unverifiable]
      return "archived" if row[:archived]
      return "workflow missing" if row[:workflow_missing]
      return "no version" if row[:version].nil?

      run = row[:run]
      if run && run["status"] != "completed"
        return "release #{run["status"]}"
      end

      if row[:ahead].to_i.positive?
        return "needs release (#{row[:ahead]})"
      end

      if run && run["conclusion"] == "failure"
        return "last release failed"
      end
      return "no tag" unless row[:tag]

      "up to date"
    end

    def discover(findings)
      repos = org_repos
      unless repos
        findings[:notices] <<
          "organization discovery unavailable (token cannot list #{org} repositories)"
        return
      end

      known = entries.map { |e| e["id"] } + retired_ids
      markers = Array(roster["flavor_markers"])
      repos.each do |repo|
        name = repo["name"]
        next unless name.start_with?("metanorma-")
        next if repo["archived"]

        id = name.delete_prefix("metanorma-")
        next if known.include?(id)

        branch = repo["default_branch"] || "main"
        has_release = %w[release.yml release_github_packages.yml].any? do |file|
          raw_exists?(name, branch, ".github/workflows/#{file}")
        end
        is_flavor = markers.any? do |marker|
          raw_exists?(name, branch, marker.sub("<id>", id))
        end
        next unless is_flavor

        if has_release
          findings[:drift] <<
            "#{org}/#{name}: flavour repository with a release workflow " \
            "is missing from flavors.yml"
        else
          findings[:gaps] <<
            "#{org}/#{name}: flavour repository has no release workflow " \
            "(add one or add the repository to retired)"
        end
      end
    rescue Error => e
      findings[:notices] << "organization discovery failed: #{e.message}"
    end

    def raw_exists?(repo_name, branch, path)
      @raw_cache[[repo_name, branch, path]] ||= client.raw_status(
        "#{RAW_ROOT}/#{org}/#{repo_name}/#{branch}/#{path}"
      ) == 200
    end

    def org_repos
      all = []
      page = 1
      loop do
        code, data, = client.get_json(
          "#{API_ROOT}/orgs/#{org}/repos?per_page=100&page=#{page}&type=all"
        )
        return nil unless code == 200 && data.is_a?(Array)

        all.concat(data)
        break if data.size < 100

        page += 1
      end
      all
    end
  end

  module CLI
    module_function

    def token
      env = ENV["GH_TOKEN"].to_s.strip
      env = ENV["GITHUB_TOKEN"].to_s.strip if env.empty?
      return env unless env.empty?

      from_gh = `gh auth token 2>/dev/null`.strip
      from_gh.empty? ? nil : from_gh
    end

    def run(argv)
      options = { check: false, json: false, roster: nil }
      parser = OptionParser.new do |opts|
        opts.banner = "Usage: flavor_release_inventory.rb [options]"
        opts.on("--check", "Audit flavors.yml against the organization") { options[:check] = true }
        opts.on("--json", "Print JSON") { options[:json] = true }
        opts.on("--roster PATH", "Roster YAML (default: ../flavors.yml)") { |v| options[:roster] = v }
      end
      parser.parse!(argv)

      roster_path = options[:roster] ||
                    File.expand_path("../flavors.yml", __dir__)
      roster = YAML.safe_load_file(roster_path)
      tok = token
      abort "No GitHub token: set GH_TOKEN or authenticate gh" unless tok

      inv = Inventory.new(roster: roster, token: tok)
      if options[:check]
        findings = inv.check
        render_check(inv, findings, options[:json])
        drift = findings[:drift].any? || findings[:roster_problems].any?
        exit(drift ? 1 : 0)
      else
        rows = inv.inventory
        render_inventory(rows, options[:json])
      end
    end

    def render_inventory(rows, json)
      if json
        puts JSON.pretty_generate(rows.map { |r| r.transform_keys(&:to_s) })
        return
      end

      header = format("%-10s %-16s %-8s %-10s %-5s %-24s %s",
                      "FLAVOR", "CHANNEL", "VERSION", "TAG", "AHEAD",
                      "LAST RUN", "STATUS")
      puts header
      puts "-" * header.length
      rows.each do |r|
        run = r[:run]
        last_run = if r[:workflow_missing]
                     "workflow missing"
                   elsif run
                     date = run["created_at"].to_s[0, 10]
                     "#{run["status"] == "completed" ? run["conclusion"] : run["status"]} #{date}"
                   else
                     "-"
                   end
        puts format("%-10s %-16s %-8s %-10s %-5s %-24s %s",
                    r[:id], r[:channel], r[:version] || "-",
                    r[:tag] ? r[:tag][:name] : "-",
                    r[:ahead].nil? ? "?" : r[:ahead],
                    last_run, r[:status])
        if r[:latest_unreleased]
          puts format("           latest unreleased commit: %s", r[:latest_unreleased][0, 90])
        end
        r[:errors].each { |e| puts format("           error: %s", e) }
      end
      counts = rows.group_by { |r| r[:status] }.transform_values(&:size)
      puts
      puts "summary: #{counts.sort.map { |k, v| "#{v} #{k}" }.join(", ")}"
    end

    def render_check(inv, findings, json)
      if json
        puts JSON.pretty_generate(
          drift: findings[:drift],
          gaps: findings[:gaps],
          roster_problems: findings[:roster_problems],
          notices: findings[:notices]
        )
        return
      end

      public_count = inv.entries.count { |e| e["channel"] == "rubygems" }
      private_count = inv.entries.count { |e| e["channel"] == "github-packages" }
      puts "roster: #{inv.entries.size} flavours " \
           "(#{public_count} rubygems, #{private_count} github-packages)"
      findings[:notices].each { |n| puts "notice: #{n}" }
      findings[:roster_problems].each { |p| puts "drift: #{p}" }
      findings[:drift].each { |d| puts "drift: #{d}" }
      findings[:gaps].each { |g| puts "gap: #{g}" }
      if findings[:drift].empty? && findings[:roster_problems].empty? &&
         findings[:gaps].empty?
        puts "roster matches the organization"
      end
    end
  end
end

FlavorReleaseInventory::CLI.run(ARGV) if $PROGRAM_NAME == __FILE__
