# TaskFlow on your own machine, in three commands. Needs Docker, kind, kubectl, helm and curl.
#   make bootstrap   a three-node cluster with HTTPS, the databases and TaskFlow
#   make verify      uses TaskFlow as a person would, and checks the answers
#   make destroy     removes all of it
.PHONY: help bootstrap verify destroy

help:
	@sed -n 's/^#   //p' Makefile

bootstrap:
	@scripts/bootstrap.sh

verify:
	@scripts/verify.sh

destroy:
	kind delete cluster --name taskflow
