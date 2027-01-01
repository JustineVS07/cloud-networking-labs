import os
import psycopg
from flask import Flask, redirect, render_template_string, request

app = Flask(__name__)

PAGE = """
<!doctype html>
<title>Libro de visitas</title>
<h1>Libro de visitas</h1>
<form method="post">
  <input name="nombre" placeholder="Tu nombre" maxlength="50" required>
  <input name="mensaje" placeholder="Tu mensaje" maxlength="200" required>
  <button>Enviar</button>
</form>
<ul>
{% for nombre, mensaje in visitas %}
  <li><b>{{ nombre }}</b>: {{ mensaje }}</li>
{% endfor %}
</ul>
<small>Revision: {{ revision }}</small>
"""


def conectar():
    return psycopg.connect(
        host=os.environ["DB_HOST"],
        dbname=os.environ["DB_NAME"],
        user=os.environ["DB_USER"],
        password=os.environ["DB_PASSWORD"],
        connect_timeout=5,
    )


@app.route("/", methods=["GET", "POST"])
def inicio():
    with conectar() as db:
        db.execute(
            "CREATE TABLE IF NOT EXISTS visitas "
            "(id SERIAL PRIMARY KEY, nombre TEXT, mensaje TEXT)"
        )
        if request.method == "POST":
            db.execute(
                "INSERT INTO visitas (nombre, mensaje) VALUES (%s, %s)",
                (request.form["nombre"][:50], request.form["mensaje"][:200]),
            )
        visitas = db.execute(
            "SELECT nombre, mensaje FROM visitas ORDER BY id DESC LIMIT 20"
        ).fetchall()
    if request.method == "POST":
        return redirect("/")
    return render_template_string(
        PAGE, visitas=visitas, revision=os.environ.get("K_REVISION", "local")
    )
