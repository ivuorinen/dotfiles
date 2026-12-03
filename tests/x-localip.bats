#!/usr/bin/env bats

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
}

@test "x-localip prints version" {
  run bash local/bin/x-localip --version
  assert_success
  [[ "$output" == "x-localip version"* ]]
}

@test "x-localip help" {
  run bash local/bin/x-localip --help
  assert_success
  [[ "$output" == "Usage:"* ]]
}
