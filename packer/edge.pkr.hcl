# Bakes the same Ansible role into an image. A host made from it is never configured again, only replaced.
packer {
  required_plugins {
    docker  = { version = "~> 1.1", source = "github.com/hashicorp/docker" }
    ansible = { version = "~> 1.1", source = "github.com/hashicorp/ansible" }
  }
}

variable "version" { default = "1.0.0" }
variable "read_timeout" { default = "10s" }

source "docker" "ubuntu" {
  image  = "ubuntu:24.04"
  commit = true
  # On the lab's network, so nginx can look up "taskflow" when it checks its configuration.
  run_command = ["-d", "-i", "-t", "--name=edge-bake", "--network=labnet", "--entrypoint=/bin/sh", "--", "{{.Image}}"]
  # Both must be set. One that is empty counts as "not set", and the image would keep the /bin/sh from the line
  # above, or Ubuntu's own /bin/bash.
  changes = ["EXPOSE 80", "ENTRYPOINT [\"nginx\"]", "CMD [\"-g\", \"daemon off;\"]"]
}

build {
  name    = "taskflow-edge"
  sources = ["source.docker.ubuntu"]

  provisioner "shell" {
    environment_vars = ["DEBIAN_FRONTEND=noninteractive"] # or the time-zone package waits for an answer forever
    inline           = ["apt-get update -qq", "apt-get install -y -qq python3 > /dev/null"]
  }
  provisioner "ansible" {
    playbook_file = "../ansible/site.yml"
    groups        = ["web"]
    extra_arguments = [
      "--extra-vars",
      "ansible_connection=docker ansible_host=edge-bake ansible_user=root edge_read_timeout=${var.read_timeout}",
    ]
    ansible_env_vars = ["ANSIBLE_ROLES_PATH=../ansible/roles"]
  }
  provisioner "shell" {
    # nginx may keep running here: an image stores files, not running programs.
    inline = ["rm -f /run/nginx.pid", "apt-get clean", "rm -rf /var/lib/apt/lists/*"]
  }
  post-processor "docker-tag" {
    repository = "taskflow-edge"
    tags       = [var.version]
  }
}
