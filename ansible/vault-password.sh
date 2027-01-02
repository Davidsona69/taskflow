#!/bin/sh
# Ansible asks this script for the vault password. It comes from the environment, so it is never in a file.
printenv ANSIBLE_VAULT_PASSWORD
