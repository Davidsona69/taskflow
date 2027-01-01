# A stand-in for a virtual machine: it only offers SSH, like a fresh server would.
FROM ubuntu:24.04
RUN apt-get update -qq && apt-get install -y -qq openssh-server python3 sudo >/dev/null \
  && mkdir -p /run/sshd && useradd -m -s /bin/bash deploy \
  && echo 'deploy ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/deploy
COPY --chown=deploy:deploy --chmod=600 key.pub /home/deploy/.ssh/authorized_keys
CMD ["/usr/sbin/sshd", "-D", "-e"]
