export interface SDKErrorPayload {
  message: string;
  jsStack?: string;
  code?: string;
}

class JsResponse {
  __error?: SDKErrorPayload
}

export class SDKError extends Error {
  readonly jsStack: string;
  /** String code returned by Bridge. */
  readonly code?: string;

  constructor(message: string, jsStack: string = "Native Error", code?: string) {
    super(message);
    this.jsStack = jsStack;
    this.code = code;
    this.name = "SDKError";
  }

  static parseError(object: SDKErrorPayload): SDKError {
    try {
      const msg = object.message;
      const jsStack = object.jsStack;
      return new SDKError(msg, jsStack);
    } catch (e) {
      return new SDKError("parseError" + e.message, e.jsStack);
    }
  }

  static promiseError(str: string): SDKError | null {
    try {
      const jsonObject: JsResponse = JSON.parse(str);
      return SDKError.promiseErrorFromJson(jsonObject);
    } catch (e) {
      return null;
    }
  }

  static promiseErrorFromJson(jsonObject: JsResponse): SDKError | null {
    if (jsonObject.__error) {
      const msg = jsonObject.__error.message || "Unknown exception";
      const jsStack = jsonObject.__error.jsStack || "Unknown stack";
      const code = typeof jsonObject.__error.code === 'string' ? jsonObject.__error.code :
        msg === 'StaleScope' ? msg : undefined;
      return new SDKError(msg, jsStack, code);
    }
    return null;
  }

  toString(): string {
    return `${super.toString()} jsStack: ${this.jsStack}`;
  }
}
