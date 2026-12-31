#!/usr/bin/env bats

# Basic start-up and connection tests
# These tests expect a running container at port 8080 with the name "exist"
# Port 8080 is hardcoded as assumption

@test "container jvm responds from client" {
  run docker exec exist java -version
  [ "$status" -eq 0 ]
}

@test "container can be reached via http" {
  result=$(curl -Is http://127.0.0.1:8080/ | grep -o 'Jetty')
  [ "$result" == 'Jetty' ]
}

@test "container reports healthy to docker" {
  result=$(docker ps | grep -c 'healthy')
  [ "$result" -eq 1 ]
}

@test "logs show clean start" {
  result=$(docker logs exist | grep -o 'Server has started')
  [ "$result" == 'Server has started' ]
}

# Make sure the package has been deployed
# Expected count is number of declared expath dependencies + 1 (the app itself)
# This is only meaningful for unexploded containers
@test "logs show package deployment" {
  skip
  result=$(docker logs exist | grep -ow -c 'http://existsolutions.com/apps/tei-publisher')
  expected=4
  [ "$result" -eq $expected ]
}

@test "application responds" {
  # -L follows the app's redirect to index.html, so the effective URL is reported as well:
  # without it a failure says only "status != 200", which does not distinguish "the app
  # isn't deployed" (404) from "the redirect target is broken" (404 on index.html) or a
  # module that fails to compile (500). -m 60 because the first request after startup
  # compiles a lot of XQuery and can legitimately take a while.
  result=$(curl -s -L -m 60 -o /dev/null -w "%{http_code} %{url_effective}" http://127.0.0.1:8080/exist/apps/tei-publisher/)
  status="${result%% *}"
  if [ "$status" -ne 200 ]; then
    echo "# curl: $result"
    curl -s -m 60 -i http://127.0.0.1:8080/exist/apps/tei-publisher/ | head -40 | sed 's/^/# /'
  fi
  [ "$status" -eq 200 ]
}

@test "logs are error free" {
  result=$(docker logs exist | grep -ow -c 'ERROR' || true)
  [ "$result" -eq 0 ]
}

@test "no fatalities in logs" {
  result=$(docker logs exist | grep -ow -c 'FATAL' || true)
  [ "$result" -eq 0 ]
}

# Check for cgroup config warning 
@test "check logs for cgroup file warning" {
  result=$(docker logs exist | grep -ow -c 'Unable to open cgroup memory limit file' || true)
  [ "$result" -eq 0 ]
}
