// The bucket upstream's compose creates in a one-shot container, then the migrations,
// which dump the database to /backups first. Both are idempotent: this runs on every start.
import { CreateBucketCommand, HeadBucketCommand, S3Client } from "@aws-sdk/client-s3";

const s3 = new S3Client({
  endpoint: process.env.S3_ENDPOINT,
  region: process.env.S3_REGION,
  forcePathStyle: true,
  credentials: {
    accessKeyId: process.env.S3_ACCESS_KEY_ID!,
    secretAccessKey: process.env.S3_SECRET_ACCESS_KEY!,
  },
});
const Bucket = process.env.S3_BUCKET!;
try {
  await s3.send(new HeadBucketCommand({ Bucket }));
} catch {
  await s3.send(new CreateBucketCommand({ Bucket }));
  console.log(`bucket created: ${Bucket}`);
}

const migrate = Bun.spawnSync(["bun", "run", "packages/db/src/migrate.ts"], {
  cwd: "/app",
  stdout: "inherit",
  stderr: "inherit",
});
process.exit(migrate.exitCode ?? 1);

