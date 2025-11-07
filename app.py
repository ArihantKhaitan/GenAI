from flask import Flask, render_template_string, request
from agent import GenaiAgent

app = Flask(__name__)
agent = GenaiAgent("llama3")

HTML = """
<!DOCTYPE html>
<html>
<head>
    <title>GenAI Agent</title>
</head>
<body>
    <h1>🤖 GenAI Agent (Ollama)</h1>
    <form method="POST">
        <textarea name="prompt" rows="4" cols="50" placeholder="Ask me anything..."></textarea><br><br>
        <button type="submit">Ask</button>
    </form>
    {% if response %}
        <h2>Response:</h2>
        <p>{{response}}</p>
    {% endif %}
</body>
</html>
"""

@app.route("/", methods=["GET", "POST"])
def home():
    response = None
    if request.method == "POST":
        user_input = request.form["prompt"]
        response = agent.ask(user_input)
    return render_template_string(HTML, response=response)

if __name__ == "__main__":
    app.run(debug=True)
