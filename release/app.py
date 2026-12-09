import pandas as pd
from pydantic import BaseModel, Field
from pathlib import Path
import os 
import joblib
from fastapi import FastAPI

app = FastAPI(title="Bank Marketing")

version = os.environ.get("MODEL_VERSION", "v1")
if version not in {"v1", "v2"}:
    raise ValueError("MODEL_VERSION doit valoir v1 ou v2")

chemin_modele = Path(__file__).resolve().parent / "artefacts" / f"modele-{version}.joblib"
modele = joblib.load(chemin_modele)


@app.get("/health")
def verifier_service():
    return {"status": "pret", "version": version}

class Client(BaseModel):
    age: int
    job: str
    marital: str
    education: str
    default: str
    balance: int
    housing: str
    loan: str
    contact: str
    day: int
    month: str
    campaign: int
    pdays: int
    previous: int
    poutcome: str


class RequetePrediction(BaseModel):
    instances: list[Client] = Field(min_length=1)


@app.post("/predict")
def predire(requete: RequetePrediction):
    clients = pd.DataFrame([client.model_dump() for client in requete.instances])
    predictions = modele.predict(clients).tolist()
    return {"version": version, "predictions": predictions}