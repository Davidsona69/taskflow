.PHONY: test up down

test: .venv
	.venv/bin/ruff check .
	.venv/bin/python -m pytest -q

.venv: requirements.txt requirements-dev.txt
	python3 -m venv .venv
	.venv/bin/pip install -q -r requirements.txt -r requirements-dev.txt
	touch .venv

up:
	kind get clusters | grep -qx myservice || kind create cluster --name myservice --wait 120s
	docker build -q -t myservice:local .
	kind load docker-image myservice:local --name myservice
	helm upgrade --install myservice chart --set image.repository=myservice --set image.tag=local --atomic --timeout 3m
	@echo "Look at it: kubectl port-forward service/myservice 8000:80, then http://localhost:8000/docs"

down:
	kind delete cluster --name myservice
