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
  # `docker ps | grep -c healthy` used to be the whole check, and it is not a property of
  # this setup: the images used here (duncdrum/existdb:*) declare no HEALTHCHECK, and the
  # run flags in the workflow only configure a check - they cannot create one. So the test
  # passed or failed depending on whether some *other* container happened to be healthy at
  # that instant, and it went red on 6.4.0 in a run where the app then answered 200.
  # Ask docker for this container's state instead: always require it to be running, and
  # require "healthy" (with a bounded wait, since the first probes run while eXist is still
  # starting) only when the image actually declares a health check.
  run docker inspect --format '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}no-healthcheck{{end}}' exist
  echo "# inspect: $output"
  [ "$status" -eq 0 ]
  [ "${output#* }" != "" ]
  case "$output" in
    "running no-healthcheck")
      # Nothing to wait for; tests 2, 4 and 6 cover "it is actually up and serving".
      ;;
    "running healthy")
      ;;
    "running "*)
      for _ in $(seq 1 60); do
        sleep 1
        state=$(docker inspect --format '{{.State.Health.Status}}' exist)
        [ "$state" = "healthy" ] && return 0
      done
      echo "# health never turned healthy:"
      docker inspect --format '{{json .State.Health}}' exist | sed 's/^/# /'
      return 1
      ;;
    *)
      return 1
      ;;
  esac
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
  #
  # Retried with a bounded wait: the container reports ready (JVM up, Jetty serving) before
  # the app's own modules have finished compiling, so a single request issued right after
  # start-up occasionally sees a 404/500 that is gone a second later. That was the one racy
  # check in this file - it went red on containers where the very next request answered 200.
  for _ in $(seq 1 30); do
    result=$(curl -s -L -m 60 -o /dev/null -w "%{http_code} %{url_effective}" http://127.0.0.1:8080/exist/apps/tei-publisher/)
    status="${result%% *}"
    [ "$status" -eq 200 ] && return 0
    sleep 2
  done
  echo "# curl: $result (last of 30 attempts, 2s apart)"
  curl -s -m 60 -i http://127.0.0.1:8080/exist/apps/tei-publisher/ | head -40 | sed 's/^/# /'
  return 1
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
