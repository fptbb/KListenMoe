import requests
import getpass
import sys

def get_listen_moe_token():
    print("=== LISTEN.moe CLI Login (GraphQL v4/v5) ===")
    username = input("Username: ")
    password = getpass.getpass("Password: ")

    # We use a session so that any potential cookies are automatically handled
    session = requests.Session()
    headers = {"Content-Type": "application/json"}

    # 1. Primary Login Mutation
    login_query = """
    mutation login($username: String!, $password: String!) {
        login(username: $username, password: $password) {
            token
            mfa
        }
    }
    """

    payload = {
        "operationName": "login",
        "query": login_query,
        "variables": {"username": username, "password": password}
    }

    print("\nAuthenticating...")
    try:
        r = session.post("https://listen.moe/graphql", json=payload, headers=headers)
        r.raise_for_status()
        data = r.json()
    except Exception as e:
        print(f"Login request failed: {e}")
        if 'r' in locals():
            print(r.text)
        sys.exit(1)

    if "errors" in data:
        print("\n[!] GraphQL Error during login:")
        for error in data["errors"]:
            print(f" - {error.get('message')}")
        sys.exit(1)

    auth_data = data.get("data", {}).get("login", {})
    temp_token = auth_data.get("token")

    # 2. 2FA (MFA) Verification Step
    if auth_data.get("mfa"):
        print("Account has 2FA enabled.")
        mfa_code = input("Enter 2FA Code: ")

        # Add the temporary token to the headers to authorize the MFA request
        if temp_token:
            headers["Authorization"] = f"Bearer {temp_token}"

        mfa_query = """
        mutation loginMFA($token: String!) {
            loginMFA(token: $token) {
                token
            }
        }
        """

        mfa_payload = {
            "operationName": "loginMFA",
            "query": mfa_query,
            "variables": {"token": mfa_code}
        }

        print("Verifying 2FA...")
        try:
            r_mfa = session.post("https://listen.moe/graphql", json=mfa_payload, headers=headers)
            r_mfa.raise_for_status()
            data = r_mfa.json()

            if "errors" in data:
                print("\n[!] GraphQL Error during 2FA:")
                for error in data["errors"]:
                    print(f" - {error.get('message')}")
                sys.exit(1)

            auth_data = data.get("data", {}).get("loginMFA", {})

        except Exception as e:
            print(f"2FA request failed: {e}")
            sys.exit(1)

    # 3. Final Token Extraction
    final_token = auth_data.get("token")
    if final_token:
        print("\nSuccess! Your final JWT Token is:\n")
        print(final_token)
        print("\nCopy this token and paste it into the Plasmoid settings.")
    else:
        print("\nFailed to extract token. Raw response:")
        print(data)

if __name__ == "__main__":
    get_listen_moe_token()
