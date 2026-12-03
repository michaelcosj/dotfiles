// Run with mongosh --nodb inside the MongoDB container after mongod starts.
const mongo = new Mongo("mongodb://127.0.0.1:27017/?directConnection=true");
const admin = mongo.getDB("admin");
if (!admin.auth(process.env.MONGO_INITDB_ROOT_USERNAME, process.env.MONGO_INITDB_ROOT_PASSWORD)) {
  throw new Error("Cannot authenticate to the dev MongoDB instance");
}

let status;
try {
  status = admin.runCommand({ replSetGetStatus: 1 });
} catch (error) {
  status = error;
}
if (status.code === 94) {
  admin.runCommand({
    replSetInitiate: { _id: "synth-dev", members: [{ _id: 0, host: "localhost:27017" }] },
  });
} else if (status.ok !== 1) {
  throw new Error("Cannot read the dev replica-set status");
}

for (let attempt = 0; attempt < 60; attempt++) {
  if (admin.hello().isWritablePrimary) {
    const app = mongo.getDB("synth_dev");
    if (!app.getUser("synth_dev")) {
      app.createUser({
        user: "synth_dev",
        pwd: process.env.MONGO_APP_PASSWORD,
        roles: [{ role: "readWrite", db: "synth_dev" }],
      });
    }
    print("MongoDB dev replica set and application user ready");
    quit(0);
  }
  sleep(1000);
}
throw new Error("No writable primary in the dev replica set");
