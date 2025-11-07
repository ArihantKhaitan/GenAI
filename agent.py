import requests
import json

class GenaiAgent:
    def __init__(self, model="llama3"):
        self.model = model
        self.base_url = "http://localhost:11434/api/generate"

    def ask(self, prompt):
        payload = {
            "model": self.model,
            "prompt": prompt,
            "stream": False
        }
        response = requests.post(self.base_url, json=payload)
        if response.status_code == 200:
            return json.loads(response.text)["response"]
        else:
            return f"Error: {response.text}"
