import pytest


@pytest.mark.django_db
def test_raiz_redireciona_para_documentacao(client):
    res = client.get("/")
    assert res.status_code == 302
    assert res["Location"] == "/api/doc/"


@pytest.mark.django_db
def test_documentacao_swagger_disponivel(client):
    assert client.get("/api/doc/").status_code == 200
    assert client.get("/api/schema/").status_code == 200
