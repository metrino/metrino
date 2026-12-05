# Getting Started

To test out the Metrino locally, the easiest approach is to use [Docker Compose](https://docs.docker.com/compose/). To do this, you will need the following tools installed: 

- [Git Bash](https://gitforwindows.org/) (Windows only) or [`git`](https://git-scm.com/) 
- [Docker Desktop](https://www.docker.com/products/docker-desktop/)

To run Metrino (no admin panel):
```bash
git clone https://github.com/metrino/metrino.git
cd metrino
docker compose up --build -d
```

This will download, build, and run Metabase, Trino, and two sample data sources. You can then access the Metabase interface at [localhost:8080](http://localhost:8080). The preconfigured credentials are:
```
Username: admin@example.com
Password: q1q1q1q1
```

### Metrino admin panel

To run the admin panel, you will need [Node](https://nodejs.org/en/download) installed. Then, you can run:
```bash
cd web/frontend
npm install
npm run dev
```

You can then access the admin panel dashboard at [localhost:5173/admin/](http://localhost:5173/admin/).
