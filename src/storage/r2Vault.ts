import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import {
  DeleteObjectCommand,
  GetObjectCommand,
  PutObjectCommand,
  S3Client,
} from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { inferAttachmentKind } from '../llm/multimodal.js';
import { StoredFile } from '../types/index.js';

export interface UploadVaultInput {
  userId: string;
  filename: string;
  mimeType: string;
  dataBase64: string;
  extractedSummary?: string;
}

export class CloudflareR2VaultService {
  readonly backend: 'cloudflare-r2' | 'local-vault';
  private s3: S3Client | null = null;
  private bucket: string;
  private publicUrl: string;
  private localDir: string | null;

  constructor(
    private store: IMemoryStore,
    opts?: {
      accountId?: string;
      accessKeyId?: string;
      secretAccessKey?: string;
      bucketName?: string;
      publicUrl?: string;
      localDir?: string | null;
    }
  ) {
    const accountId = (opts?.accountId ?? config.R2_ACCOUNT_ID).trim();
    const accessKeyId = (opts?.accessKeyId ?? config.R2_ACCESS_KEY_ID).trim();
    const secretAccessKey = (opts?.secretAccessKey ?? config.R2_SECRET_ACCESS_KEY).trim();
    this.bucket = (opts?.bucketName ?? config.R2_BUCKET_NAME).trim();
    this.publicUrl = (opts?.publicUrl ?? config.R2_PUBLIC_URL).trim().replace(/\/$/, '');
    this.localDir =
      opts && 'localDir' in opts
        ? opts.localDir ?? null
        : process.env.VERCEL
          ? null
          : path.resolve(process.cwd(), config.LOCAL_VAULT_DIR);

    if (accountId && accessKeyId && secretAccessKey && this.bucket) {
      this.backend = 'cloudflare-r2';
      this.s3 = new S3Client({
        region: 'auto',
        endpoint: `https://${accountId}.r2.cloudflarestorage.com`,
        credentials: { accessKeyId, secretAccessKey },
      });
    } else {
      this.backend = 'local-vault';
    }
  }

  getStatus() {
    return {
      backend: this.backend,
      bucket: this.bucket || null,
      configured: this.backend === 'cloudflare-r2',
    };
  }

  async uploadBase64(input: UploadVaultInput): Promise<StoredFile> {
    const fileId = crypto.randomUUID();
    const safeName = (input.filename || 'file.bin').replace(/[^a-zA-Z0-9._-]/g, '_').slice(0, 120);
    const buffer = Buffer.from(input.dataBase64, 'base64');
    const objectKey = `users/${input.userId}/${fileId}-${safeName}`;
    const kind = inferAttachmentKind(input.mimeType);

    if (this.s3) {
      await this.s3.send(
        new PutObjectCommand({
          Bucket: this.bucket,
          Key: objectKey,
          Body: buffer,
          ContentType: input.mimeType,
          Metadata: {
            userid: input.userId,
            originalfilename: safeName,
          },
        })
      );
    } else if (this.localDir) {
      const fullPath = path.join(this.localDir, objectKey);
      await fs.mkdir(path.dirname(fullPath), { recursive: true });
      await fs.writeFile(fullPath, buffer);
    }

    return this.store.createStoredFile({
      id: fileId,
      userId: input.userId,
      filename: input.filename || safeName,
      mimeType: input.mimeType,
      kind,
      sizeBytes: buffer.length,
      storageBackend: this.backend,
      objectKey,
      extractedSummary: input.extractedSummary ?? '',
    });
  }

  async getDownloadUrl(file: StoredFile, expiresInSeconds = 900): Promise<string> {
    if (file.storageBackend === 'cloudflare-r2' && this.s3) {
      if (this.publicUrl) {
        return `${this.publicUrl}/${file.objectKey}`;
      }
      const cmd = new GetObjectCommand({
        Bucket: this.bucket,
        Key: file.objectKey,
      });
      return getSignedUrl(this.s3, cmd, { expiresIn: expiresInSeconds });
    }
    return `/api/users/${encodeURIComponent(file.userId)}/files/${encodeURIComponent(file.id)}/download`;
  }

  async readLocalBuffer(file: StoredFile): Promise<Buffer | null> {
    if (!this.localDir) return null;
    try {
      const fullPath = path.join(this.localDir, file.objectKey);
      return await fs.readFile(fullPath);
    } catch {
      return null;
    }
  }

  async deleteFile(fileId: string, userId: string): Promise<boolean> {
    const file = await this.store.getStoredFile(fileId, userId);
    if (!file) return false;

    if (file.storageBackend === 'cloudflare-r2' && this.s3) {
      await this.s3
        .send(
          new DeleteObjectCommand({
            Bucket: this.bucket,
            Key: file.objectKey,
          })
        )
        .catch(() => undefined);
    } else if (this.localDir) {
      const fullPath = path.join(this.localDir, file.objectKey);
      await fs.unlink(fullPath).catch(() => undefined);
    }

    return this.store.deleteStoredFile(fileId, userId);
  }
}
